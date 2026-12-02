module

public import PackedWire
public import Elixir.Protox.Decode

@[expose] public section

namespace Packed
open Lynx Lynx.Term.Bitstring Elixir.Protox.Decode

inductive Width where | u32 | u64

def Width.bits : Width → Nat | .u32 => 32 | .u64 => 64

def Width.scalar : Width → Term → Except Exception Term
  | .u32 => «parse_uint32/1»
  | .u64 => «parse_uint64/1»

def Width.packed : Width → Term → Term → Except Exception Term
  | .u32 => «parse_repeated_uint32/2»
  | .u64 => «parse_repeated_uint64/2»

def Width.clip (size : Width) (n : Nat) := Term.integer (n % 2^size.bits : Nat)

theorem truncate32 (n : Nat) : «truncate_unsigned32/1» (.integer n) = .ok (Width.u32.clip n) := by
  change Except.ok (Term.integer ((n &&& (2^32 - 1) : Nat) : Int)) = _
  rw [Nat.and_two_pow_sub_one_eq_mod]
  rfl

theorem truncate64 (n : Nat) : «truncate_unsigned64/1» (.integer n) = .ok (Width.u64.clip n) := by
  change Except.ok (Term.integer ((n &&& (2^64 - 1) : Nat) : Int)) = _
  rw [Nat.and_two_pow_sub_one_eq_mod]
  rfl

theorem scalar_step (size : Width) (w : Word) (tail : List Bool) (ht : tail.length % 8 = 0) :
    size.scalar (ofBits (w.put tail)) = .ok (.tuple #[size.clip w.value, ofBits tail]) := by
  cases size <;> simp [Width.scalar, «parse_uint32/1», «parse_uint64/1», decoded w tail ht,
    truncate32, truncate64]

theorem nonempty_byte (f : Bool) (d : Fin 128) (xs : List Bool) :
    matchEnd (ofBits (byte f d xs)) = false := by simp [matchEnd_bits, byte]

theorem empty (size : Width) (acc : Term) : size.packed acc (ofBits []) = .ok acc := by
  cases size <;> simp only [Width.packed]
  · rw [«parse_repeated_uint32/2».eq_def]; rfl
  · rw [«parse_repeated_uint64/2».eq_def]; rfl

theorem four (size : Width) (a b c d : Fin 128) (acc : Term) (xs : List Bool)
    (ht : xs.length % 8 = 0) :
    size.packed acc (ofBits (byte false a (byte false b (byte false c (byte false d xs))))) =
      size.packed (.cons (.integer d.val) (.cons (.integer c.val)
        (.cons (.integer b.val) (.cons (.integer a.val) acc)))) (ofBits xs) := by
  cases size <;> simp only [Width.packed]
  all_goals
    conv => lhs; first | rw [«parse_repeated_uint32/2».eq_def] | rw [«parse_repeated_uint64/2».eq_def]
    simp only [nonempty_byte, read_flag, read_digit, read_tail _ ht, Bool.false_eq_true,
      ite_false, extract_some]

private theorem skip_zero {α : Type} (yes : Unit → α) (no : Term → α) :
    «parse_repeated_uint32/2».match_4 (fun _ => α) (.integer 1) yes no = no (.integer 1) := rfl

set_option maxHeartbeats 8000000
set_option maxRecDepth 8192

theorem long (size : Width) (d : Fin 128) (w : Word) (acc : Term) (xs : List Bool)
    (ht : xs.length % 8 = 0) :
    size.packed acc (ofBits ((Word.more d w).put xs)) =
      size.packed (.cons (size.clip (Word.more d w).value) acc) (ofBits xs) := by
  have scalar := scalar_step size (.more d w) xs ht
  cases w
  iterate 8 (case' more => cases ‹Word›)
  all_goals
    simp only [Word.put] at scalar ⊢
    cases size <;> simp only [Width.packed, Width.scalar] at scalar ⊢
    all_goals
      conv => lhs; first | rw [«parse_repeated_uint32/2».eq_def] | rw [«parse_repeated_uint64/2».eq_def]
      simp (disch := omega) only [nonempty_byte, read_flag, read_digit, read_tail _ ht,
        Bool.false_eq_true, ite_false, ite_true, extract_some, ↓skip_zero, left_shift,
        Int.reduceToNat, bind, Except.bind, pure, Except.pure, combine, Nat.reducePow,
        truncate32, truncate64, scalar]
      first
      | rfl
      | apply congrArg (fun n : Nat => «parse_repeated_uint32/2» (.cons (Width.u32.clip n) acc) (ofBits xs))
        simp only [Word.value] <;> omega
      | apply congrArg (fun n : Nat => «parse_repeated_uint64/2» (.cons (Width.u64.clip n) acc) (ofBits xs))
        simp only [Word.value] <;> omega

end Packed
