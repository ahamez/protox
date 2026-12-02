module

public import Elixir.Protox.Varint

@[expose] public section

namespace Packed
open Lynx Lynx.Term.Bitstring Erlang.erlang Elixir.Protox.Varint

-- Every terminated varint has one final digit and any number of continuation
-- digits. A zero high digit is allowed, so this includes overlong encodings.
inductive Word where
  | last (d : Fin 128)
  | more (d : Fin 128) (rest : Word)

def Word.value : Word → Nat
  | .last d => d.val
  | .more d w => d.val + 128 * w.value

def byte (flag : Bool) (d : Fin 128) (tail : List Bool) :=
  flag :: integerBits d.val 7 false ++ tail

def Word.put : Word → List Bool → List Bool
  | .last d, tail => byte false d tail
  | .more d w, tail => byte true d (w.put tail)

def payload (ws : List Word) := ws.foldr Word.put []

theorem aligned_byte (f : Bool) (d : Fin 128) (xs : List Bool) (h : xs.length % 8 = 0) :
    (byte f d xs).length % 8 = 0 := by simp [byte]; omega

theorem aligned_put (w : Word) (xs : List Bool) (h : xs.length % 8 = 0) :
    (w.put xs).length % 8 = 0 := by induction w <;> simp_all [Word.put, aligned_byte]

theorem aligned_payload (ws : List Word) : (payload ws).length % 8 = 0 := by
  induction ws <;> simp_all [payload, aligned_put]

theorem read_flag (f : Bool) (d : Fin 128) (xs : List Bool) :
    matchInteger (ofBits (byte f d xs)) (.integer 1) 1 false false =
      some (.integer (if f then 1 else 0), ofBits (integerBits d.val 7 false ++ xs)) := by
  cases f <;> apply matchInteger_prefix [_] _

theorem read_digit (d : Fin 128) (xs : List Bool) :
    matchInteger (ofBits (integerBits d.val 7 false ++ xs)) (.integer 7) 1 false false =
      some (.integer d.val, ofBits xs) := by
  simpa [decodeInteger_integerBits, Nat.mod_eq_of_lt d.isLt, Int.natCast_emod] using
    matchInteger_prefix (integerBits d.val 7 false) xs

theorem read_tail (xs : List Bool) (h : xs.length % 8 = 0) :
    matchTail (ofBits xs) (.atom "all") 8 = true := by
  simp only [matchTail, ofBits, pack_bitSize]
  simp [h]

theorem left_shift (d : Nat) (s : Int) (h : 0 ≤ s) :
    «bsl/2» (.integer d) (.integer s) = .ok (.integer (d <<< s.toNat : Nat)) := by
  obtain ⟨s, rfl⟩ := Int.eq_ofNat_of_zero_le h
  rfl

theorem combine (a d s : Nat) (h : a < 2 ^ s) :
    «bor/2» (.integer a) (.integer (d <<< s : Nat)) = .ok (.integer (a + d * 2^s : Nat)) := by
  change (Except.ok (Term.integer ((a ||| (d <<< s) : Nat) : Int)) : Except Exception Term) = _
  rw [Nat.or_comm, ← Nat.shiftLeft_add_eq_or_of_lt h, Nat.shiftLeft_eq, Nat.add_comm]

theorem fallback (w : Word) (a s : Nat) (tail : List Bool)
    (ht : tail.length % 8 = 0) (ha : a < 2^s) :
    «do_decode/3» (.integer a) (.integer s) (ofBits (w.put tail)) =
      .ok (.tuple #[.integer (a + w.value * 2^s : Nat), ofBits tail]) := by
  induction w generalizing a s with
  | last d =>
    rw [«do_decode/3».eq_def]
    simp [-Int.natCast_shiftLeft, Word.put, Word.value, read_flag, read_digit, read_tail _ ht,
      left_shift, combine _ _ _ ha]
  | more d w ih =>
    have bound : a + d.val * 2^s < 2^(s+7) := by
      rw [Nat.pow_add]
      have := Nat.mul_le_mul_right (2^s) (show d.val ≤ 127 by omega)
      omega
    have next := ih (a + d.val * 2^s) (s+7) bound
    rw [«do_decode/3».eq_def]
    simp [-Int.natCast_shiftLeft, Word.put, Word.value, read_flag, read_digit, read_tail,
      aligned_put, ht, left_shift, combine _ _ _ ha, Nat.pow_add,
      Nat.mul_assoc, Nat.mul_comm, Nat.add_assoc] at next ⊢
    simpa [Int.mul_add, Int.add_mul, Int.mul_comm] using next

-- Split only the unrolled widths. The last branch keeps the remaining word arbitrary.
theorem reject_one {α : Type} (yes : Unit → α) (no : Term → α) :
    «do_decode/3».match_4 (fun _ => α) (.integer 1) yes no = no (.integer 1) := rfl

set_option maxRecDepth 8192
set_option maxHeartbeats 8000000

theorem decoded (w : Word) (tail : List Bool) (ht : tail.length % 8 = 0) :
    «decode/1» (ofBits (w.put tail)) = .ok (.tuple #[.integer w.value, ofBits tail]) := by
  have slow := fallback w 0 0 tail ht (by decide)
  simp only [Nat.pow_zero, Nat.mul_one, Nat.zero_add] at slow
  cases w
  iterate 7 (case' more => cases ‹Word›)
  all_goals
    simp only [Word.put] at slow ⊢
    rw [«decode/1»]
    simp (disch := omega) only [read_flag, read_digit, read_tail _ ht,
      Bool.false_eq_true, ite_false, ite_true, extract_some, ↓reject_one, left_shift,
      Int.reduceToNat, bind, Except.bind, pure, Except.pure, combine, Nat.reducePow]
    first
    | exact slow
    | apply congrArg (fun n : Nat => Except.ok (Term.tuple #[.integer n, ofBits tail]))
      simp only [Word.value] <;> omega

end Packed
