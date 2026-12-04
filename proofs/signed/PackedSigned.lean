module

public import PackedWire
public import Elixir.Protox.Decode

@[expose] public section

namespace Packed.Signed
open Lynx Lynx.Term.Bitstring Elixir.Protox.Decode

inductive Width where | int32 | int64 | sint32 | sint64

def Width.bits : Width → Nat | .int32 | .sint32 => 32 | .int64 | .sint64 => 64

def scalar : Width → Term → Except Exception Term
  | .int32 => «parse_int32/1»
  | .int64 => «parse_int64/1»
  | .sint32 => «parse_sint32/1»
  | .sint64 => «parse_sint64/1»

def packed : Width → Term → Term → Except Exception Term
  | .int32 => «parse_repeated_int32/2»
  | .int64 => «parse_repeated_int64/2»
  | .sint32 => «parse_repeated_sint32/2»
  | .sint64 => «parse_repeated_sint64/2»

-- Both encodings retain the low bits before interpreting the sign.
def signed (size : Width) (n : Nat) : Int :=
  let low := n % 2^size.bits
  match size with
  | .int32 | .int64 => if 2^(size.bits-1) ≤ low then (low : Int) - 2^size.bits else (low : Int)
  | .sint32 | .sint64 => if (low : Int) % 2 = 0 then (low : Int) / 2 else -((low : Int) / 2) - 1

set_option maxRecDepth 8192
set_option maxHeartbeats 400000

theorem signed32 (n : Nat) : «truncate_signed32/1» (.integer n) = .ok (.integer (signed .int32 n)) := by
  have mask : Erlang.erlang.«band/2» (.integer n) (.integer 4294967295) =
      .ok (.integer (n % 2^32 : Nat)) := by
    change Except.ok (Term.integer ((n &&& (2^32-1) : Nat) : Int)) = _
    rw [Nat.and_two_pow_sub_one_eq_mod]
  have guard : (2147483648 ≤ (n : Int) % 4294967296) ↔
      2147483648 ≤ n % 4294967296 := by omega
  by_cases h : 2147483648 ≤ n % 4294967296 <;>
    simp [«truncate_signed32/1», mask, signed, Width.bits, guard, h]

theorem signed64 (n : Nat) : «truncate_signed64/1» (.integer n) = .ok (.integer (signed .int64 n)) := by
  have mask : Erlang.erlang.«band/2» (.integer n) (.integer 18446744073709551615) =
      .ok (.integer (n % 2^64 : Nat)) := by
    change Except.ok (Term.integer ((n &&& (2^64-1) : Nat) : Int)) = _
    rw [Nat.and_two_pow_sub_one_eq_mod]
  have guard : (9223372036854775808 ≤ (n : Int) % 18446744073709551616) ↔
      9223372036854775808 ≤ n % 18446744073709551616 := by omega
  by_cases h : 9223372036854775808 ≤ n % 18446744073709551616 <;>
    simp [«truncate_signed64/1», mask, signed, Width.bits, guard, h]

private def lowBits (size : Width) (n : Nat) := Term.integer (n % 2^size.bits : Nat)

private theorem truncate32 (n : Nat) :
    «truncate_unsigned32/1» (.integer n) = .ok (lowBits .sint32 n) := by
  change Except.ok (Term.integer ((n &&& (2^32-1) : Nat) : Int)) = _
  rw [Nat.and_two_pow_sub_one_eq_mod]
  rfl

private theorem truncate64 (n : Nat) :
    «truncate_unsigned64/1» (.integer n) = .ok (lowBits .sint64 n) := by
  change Except.ok (Term.integer ((n &&& (2^64-1) : Nat) : Int)) = _
  rw [Nat.and_two_pow_sub_one_eq_mod]
  rfl

private theorem zigzag (u : Int) (hu : 0 ≤ u) : Elixir.Protox.Zigzag.«decode/1» (.integer u) =
    .ok (.integer (if u % 2 = 0 then u / 2 else -(u / 2) - 1)) := by
  have mask : Erlang.erlang.«band/2» (.integer u) (.integer 1) = .ok (.integer (u % 2)) :=
    Erlang.erlang.«band/2_mask» u 1 hu
  by_cases even : u % 2 = 0 <;>
    simp [Elixir.Protox.Zigzag.«decode/1», mask, even, Erlang.erlang.«bsr/2», Int.shiftRight_eq_div_pow] <;> omega

private theorem zigzag32 (n : Nat) : Elixir.Protox.Zigzag.«decode/1» (lowBits .sint32 n) =
    .ok (.integer (signed .sint32 n)) :=
  zigzag _ (Int.natCast_nonneg _)

private theorem zigzag64 (n : Nat) : Elixir.Protox.Zigzag.«decode/1» (lowBits .sint64 n) =
    .ok (.integer (signed .sint64 n)) :=
  zigzag _ (Int.natCast_nonneg _)

theorem scalar_step (size : Width) (w : Word) (tail : List Bool) (ht : tail.length % 8 = 0) :
    scalar size (ofBits (w.put tail)) = .ok (.tuple #[.integer (signed size w.value), ofBits tail]) := by
  cases size <;> simp [scalar, «parse_int32/1», «parse_int64/1», «parse_sint32/1», «parse_sint64/1»,
    decoded w tail ht, signed32, signed64, truncate32, truncate64, zigzag32, zigzag64]

private theorem nonempty_byte (f : Bool) (d : Fin 128) (xs : List Bool) :
    matchEnd (ofBits (byte f d xs)) = false := by simp [matchEnd_bits, byte]

private theorem skip_zero {α : Type} (yes : Unit → α) (no : Term → α) :
    «parse_repeated_int32/2».match_4 (fun _ => α) (.integer 1) yes no = no (.integer 1) := rfl

set_option maxHeartbeats 8000000 in
theorem step (size : Width) (w : Word) (acc : Term) (xs : List Bool) (ht : xs.length % 8 = 0) :
    packed size acc (ofBits (w.put xs)) =
      packed size (.cons (.integer (signed size w.value)) acc) (ofBits xs) := by
  have one := scalar_step size w xs ht
  cases w
  -- Ten lengths are unrolled. The final branch leaves every longer tail arbitrary.
  iterate 9 (case' more => cases ‹Word›)
  all_goals
    simp only [Word.put] at one ⊢
    cases size <;> simp only [packed, scalar] at one ⊢
    all_goals
      conv =>
        lhs
        first
        | rw [«parse_repeated_int32/2».eq_def]
        | rw [«parse_repeated_int64/2».eq_def]
        | rw [«parse_repeated_sint32/2».eq_def]
        | rw [«parse_repeated_sint64/2».eq_def]
      -- Rewrite successful binds directly so the kernel shares the remaining computation.
      simp (disch := omega) only [nonempty_byte, read_flag, read_digit, read_tail _ ht,
        Bool.false_eq_true, ite_false, ite_true, extract_some, ↓skip_zero, left_shift,
        Int.reduceToNat, Lynx.Except.ok_bind, combine, Nat.reducePow, signed32, signed64,
        truncate32, truncate64, zigzag32, zigzag64, one]
      all_goals first
      | apply congrArg (fun n : Nat => «parse_repeated_int32/2» (.cons (.integer (signed .int32 n)) acc) (ofBits xs))
        simp only [Word.value] <;> omega
      | apply congrArg (fun n : Nat => «parse_repeated_int64/2» (.cons (.integer (signed .int64 n)) acc) (ofBits xs))
        simp only [Word.value] <;> omega
      | apply congrArg (fun n : Nat => «parse_repeated_sint32/2» (.cons (.integer (signed .sint32 n)) acc) (ofBits xs))
        simp only [Word.value] <;> omega
      | apply congrArg (fun n : Nat => «parse_repeated_sint64/2» (.cons (.integer (signed .sint64 n)) acc) (ofBits xs))
        simp only [Word.value] <;> omega
      | rfl

def scalarLoop (size : Width) : Nat → Term → Term → Except Exception Term
  | 0, acc, _ => .ok acc
  | n+1, acc, bytes => do
    match ← scalar size bytes with
    | .tuple ⟨[v, rest]⟩ => scalarLoop size n (.cons v acc) rest
    | _ => .error .exhausted

-- The accumulator is the untouched tail after prepending the values in wire order.
def accumulate (size : Width) (acc : Term) (ws : List Word) :=
  ws.foldl (fun tail w => .cons (.integer (signed size w.value)) tail) acc

theorem packed_values (size : Width) (ws : List Word) (acc : Term) :
    packed size acc (ofBits (payload ws)) = .ok (accumulate size acc ws) := by
  induction ws generalizing acc with
  | nil =>
    cases size <;> simp only [packed]
    · rw [«parse_repeated_int32/2».eq_def]; rfl
    · rw [«parse_repeated_int64/2».eq_def]; rfl
    · rw [«parse_repeated_sint32/2».eq_def]; rfl
    · rw [«parse_repeated_sint64/2».eq_def]; rfl
  | cons w ws ih =>
    change packed size acc (ofBits (w.put (payload ws))) = _
    rw [step _ _ _ _ (aligned_payload ws)]
    exact ih _

theorem scalar_values (size : Width) (ws : List Word) (acc : Term) :
    scalarLoop size ws.length acc (ofBits (payload ws)) = .ok (accumulate size acc ws) := by
  induction ws generalizing acc with
  | nil => rfl
  | cons w ws ih =>
    change scalarLoop size (ws.length + 1) acc (ofBits (w.put (payload ws))) = _
    simp only [scalarLoop, scalar_step _ _ _ (aligned_payload ws), bind, Except.bind]
    exact ih _

theorem packed_agrees_with_scalar (size : Width) (ws : List Word) (acc : Term) :
    packed size acc (ofBits (payload ws)) = scalarLoop size ws.length acc (ofBits (payload ws)) := by
  rw [packed_values, scalar_values]

end Packed.Signed
