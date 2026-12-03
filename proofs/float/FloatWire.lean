module

public import FloatBits
public import FloatWiden
public import Elixir.Protox.Decode

@[expose] public section

set_option maxRecDepth 8192
set_option maxHeartbeats 4000000

namespace PackedFloat
open Lynx Lynx.Term.Bitstring Elixir.Protox.Decode

def Kind.scalar : Kind → Term → Except Exception Term
  | .single => «parse_float/1»
  | .double => «parse_double/1»

def Kind.packed : Kind → Term → Term → Except Exception Term
  | .single => «parse_repeated_float/2»
  | .double => «parse_repeated_double/2»

theorem empty (k : Kind) (acc : Term) : k.packed acc (ofBits []) = .ok acc := by
  cases k <;> simp only [Kind.packed]
  · rw [«parse_repeated_float/2».eq_def]; rfl
  · rw [«parse_repeated_double/2».eq_def]; rfl

-- Core Erlang matches the infinity literals as big-endian integers over wire bytes.
def Kind.pos : Kind → Nat | .single => 0x807F | .double => 0xF07F
def Kind.neg : Kind → Nat | .single => 0x80FF | .double => 0xF0FF

def Field.float {k : Kind} (w : Field k) : Option Term :=
  match k with
  | .single => (Term.FiniteFloat.widen .binary32 w.raw).map Term.float
  | .double =>
    if h : w.raw / 2^52 % 2048 < 2047 then
      some (.float ⟨w.raw / 2^63 != 0, ⟨_, h⟩, ⟨w.raw % 2^52, Nat.mod_lt _ (by decide)⟩⟩)
    else none

private theorem readInt (a b : List Bool) (little : Bool) :
    matchInteger (ofBits (a ++ b)) (.integer a.length) 1 false little =
      some (.integer (decodeInteger a little), ofBits b) := by
  simp only [matchInteger, ofBits, pack_toBits]
  simp

def put {k : Kind} (w : Field k) (tail : List Bool) := w.bits ++ tail

theorem readFloat (k : Kind) (w : Field k) (tail : List Bool) :
    matchFloat (ofBits (put w tail)) k.width true =
      w.float.map (fun v => (v, ofBits tail)) := by
  have rd := readInt w.bits tail true
  rw [w.bits_length] at rd
  cases k <;> simp only [Kind.width] at rd ⊢
  · change matchInteger _ (.integer 32) 1 false true = _ at rd
    simp [put, matchFloat, matchNarrowFloat, rd, Field.float, Field.raw, Function.comp_def]
  · change matchInteger _ (.integer 64) 1 false true = _ at rd
    change matchInteger _ (.integer 64) 1 false true = some (.integer w.raw, ofBits tail) at rd
    by_cases h : w.raw / 2^52 % 2048 < 2047 <;>
      simp [put, matchFloat, rd, Field.float, h]

theorem float_isNone (k : Kind) (w : Field k) : w.float = none ↔ w.special := by
  cases k with
  | single =>
    rw [← w.single_exponent]
    have h := widen_isSome w.raw
    cases eq : Term.FiniteFloat.widen .binary32 w.raw <;>
      simp [Field.float, eq] <;> simp [eq] at h <;> omega
  | double =>
    rw [← w.double_exponent]
    simp only [Field.float]
    split <;> simp <;> omega

theorem infinity_special (k : Kind) (w : Field k) (h : w.big = k.pos ∨ w.big = k.neg) :
    w.special := by
  rw [w.big_value] at h
  have := w.penult.isLt
  have := w.last.isLt
  cases k <;>
    simp only [Kind.pos, Kind.neg, Field.special, Field.expLo, Field.expHi, Kind.fracBits] at * <;> omega

def Field.value {k : Kind} (w : Field k) : Term :=
  if w.big = k.pos then .atom "infinity"
  else if w.big = k.neg then .atom "-infinity"
  else w.float.getD (.atom "nan")

-- Both signs and every NaN payload use the same atom. The exact infinity
-- encodings take precedence because they also have an all-ones exponent.
theorem special_value (k : Kind) (w : Field k) (h : w.special) :
    w.value = (if w.big = k.pos then .atom "infinity"
               else if w.big = k.neg then .atom "-infinity" else .atom "nan") := by
  simp only [Field.value, (float_isNone k w).mpr h, Option.getD_none]

theorem finite_value (k : Kind) (w : Field k) (v : Term) (h : w.float = some v) : w.value = v := by
  have notSpecial : ¬w.special := by rw [← float_isNone, h]; simp
  have pos : w.big ≠ k.pos := fun eq => notSpecial (infinity_special k w (.inl eq))
  have neg : w.big ≠ k.neg := fun eq => notSpecial (infinity_special k w (.inr eq))
  simp [Field.value, pos, neg, h]

private def piece (n width : Nat) (tail : List Bool) := integerBits n width false ++ tail

private theorem readPiece (n width : Nat) (tail : List Bool) (fit : n < 2^width) :
    matchInteger (ofBits (piece n width tail)) (.integer width) 1 false false =
      some (.integer n, ofBits tail) := by
  have rd := readInt (integerBits n width false) tail false
  simpa only [integerBits_length, decodeInteger_integerBits, Nat.mod_eq_of_lt fit, piece] using rd

private theorem byte_split (k : Kind) (b : Byte) :
    byteBits b = integerBits (b.val / 2^k.fracBits : Nat) (8-k.fracBits) false ++
      integerBits (b.val % 2^k.fracBits : Nat) k.fracBits false := by
  cases k <;> revert b <;> decide +kernel

private theorem split_sign (b : Byte) :
    byteBits b = integerBits (b.val / 128 : Nat) 1 false ++ integerBits (b.val % 128 : Nat) 7 false := by
  revert b
  decide +kernel

theorem scalar_step (k : Kind) (w : Field k) (tail : List Bool) (aligned : tail.length % 8 = 0) :
    k.scalar (ofBits (put w tail)) = .ok (.tuple #[w.value, ofBits tail]) := by
  let t4 := piece w.expHi 7 tail
  let t3 := piece (w.last.val/128) 1 t4
  let t2 := piece (w.penult.val % 2^k.fracBits) k.fracBits t3
  let t1 := piece w.expLo (8-k.fracBits) t2
  have splitBits : put w tail = wire w.low ++ t1 := by
    simp only [put, Field.bits, wire, List.flatMap_append, List.flatMap_cons, List.flatMap_nil,
      List.append_nil, List.append_assoc]
    rw [byte_split k w.penult, split_sign w.last]
    simp [t1, t2, t3, t4, piece, Field.expLo, Field.expHi, List.append_assoc]
  have low := readInt (wire w.low) t1 false
  rw [← splitBits, wire_length, w.size] at low
  have full := readInt w.bits tail false
  change matchInteger (ofBits (put w tail)) _ 1 false false =
    some (.integer w.big, ofBits tail) at full
  rw [w.bits_length] at full
  have el := readPiece w.expLo (8-k.fracBits) t2 (by
    have := w.penult.isLt; cases k <;> simp [Field.expLo, Kind.fracBits] <;> omega)
  have frac := readPiece (w.penult.val % 2^k.fracBits) k.fracBits t3 (Nat.mod_lt _ (Nat.two_pow_pos _))
  have sign := readPiece (w.last.val/128) 1 t4 (by have := w.last.isLt; omega)
  have eh := readPiece w.expHi 7 tail (Nat.mod_lt _ (by decide))
  have okTail : matchTail (ofBits tail) (.atom "all") 8 = true := by
    simp only [matchTail, ofBits, pack_bitSize]; simp [aligned]
  have rf := readFloat k w tail
  change matchInteger (ofBits t1) _ _ _ _ = _ at el
  change matchInteger (ofBits t2) _ _ _ _ = _ at frac
  change matchInteger (ofBits t3) _ _ _ _ = _ at sign
  change matchInteger (ofBits t4) _ _ _ _ = _ at eh
  cases k <;> simp only [Kind.scalar, Kind.width, Kind.lowBytes, Kind.fracBits,
    Nat.reduceMul, Nat.reduceSub] at low full el frac sign eh rf ⊢
  all_goals
    first | change matchInteger _ (.integer 32) 1 false false = _ at full
          | change matchInteger _ (.integer 64) 1 false false = _ at full
    first | change matchInteger _ (.integer 16) 1 false false = _ at low
          | change matchInteger _ (.integer 48) 1 false false = _ at low
    first | change matchInteger _ (.integer 1) 1 false false = _ at el
          | change matchInteger _ (.integer 4) 1 false false = _ at el
    first | change matchInteger _ (.integer 7) 1 false false = _ at frac
          | change matchInteger _ (.integer 4) 1 false false = _ at frac
    change matchInteger _ (.integer 1) 1 false false = _ at sign
    change matchInteger _ (.integer 7) 1 false false = _ at eh
  all_goals
    simp only [«parse_float/1», «parse_double/1», full, low, el, frac, sign, eh, rf, okTail, extract_some]
    have eq := float_isNone _ w
    cases hf : w.float with
    | none =>
      have sp := eq.mp hf
      simp only [Field.special, Kind.fracBits, Nat.reduceSub, Nat.reducePow] at sp
      obtain ⟨hl, hh⟩ := sp
      simp only [hl, hh, Field.value, hf, Option.getD_none, Kind.pos, Kind.neg]
      repeat' split
      all_goals try rfl
      all_goals exfalso; simp only [Term.integer.injEq] at * <;> try omega
      all_goals grind only
    | some v =>
      have val := finite_value _ w v hf
      have ns : ¬w.special := by rw [← eq, hf]; simp
      have np := fun h => ns (infinity_special _ w (.inl h))
      have nn := fun h => ns (infinity_special _ w (.inr h))
      simp only [Kind.pos, Kind.neg] at np nn
      simp only [Field.special, Kind.fracBits, Nat.reduceSub, Nat.reducePow] at ns
      simp only [val, Option.map_some, extract_some, okTail]
      repeat' split
      all_goals try rfl
      all_goals exfalso; simp only [Term.integer.injEq] at * <;> try omega
      all_goals grind only

end PackedFloat
