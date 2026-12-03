module

public import Lynx.Term.FiniteFloat
import all Lynx.Term.FiniteFloat.Rounding

public section

namespace PackedFloat
open Lynx.Term Float.Model Float.Model.UnpackedFloat

-- A finite binary32 significand has at most 24 bits. Its binary exponent
-- stays well below the binary64 overflow boundary throughout widening.
private theorem rounded_finite (s : Sign) (m : Nat) (e : Int)
    (pos : 0 < m) (small : m < 2^24) (top : e ≤ 128) :
    (pack .binary64 (round .binary64 s m e)).toNat / 2^52 % 2048 < 2047 := by
  apply Rounding.pack_finite
  let shift := (e - Format.binary64.targetExponent (totalExponent m e)).toNat
  have powpos := Nat.two_pow_pos shift
  have small₂ : 2^shift < 2^(shift+1) := by rw [Nat.pow_succ]; omega
  have h := Rounding.round_below_one s m (2^shift) (shift+1) (e+1) pos powpos (by omega) small₂ (by omega)
  have sub : e+1 - ((shift+1 : Nat) : Int) = e - shift := by omega
  rw [sub] at h
  unfold round decreaseExponent
  simp only [Nat.shiftLeft_eq]
  rcases h with z | ⟨fm, fe, p, eq, bound⟩
  · exact Or.inl ⟨s, z⟩
  · exact Or.inr ⟨s, fm, fe, p, eq, bound⟩

set_option maxHeartbeats 4000000 in
theorem widen_isSome (n : Nat) :
    (FiniteFloat.widen .binary32 n).isSome = decide (n / 2^23 % 256 < 255) := by
  let b : BitVec 32 := BitVec.ofNat 32 n
  let ex := unpackExponent (spec := .binary32) b
  let mant := unpackMantissa (spec := .binary32) b
  have expo : ex.toNat = n / 2^23 % 256 := by
    change ((n % 4294967296) >>> 23) % 256 = _
    rw [Nat.shiftRight_eq_div_pow]
    omega
  have top : ex = -1#8 ↔ n / 2^23 % 256 = 255 := by
    rw [← expo, ← BitVec.toNat_inj]; rfl
  have mb := mant.isLt
  have eb := ex.isLt
  change mant.toNat < 2^23 at mb
  change ex.toNat < 256 at eb
  let s := Sign.ofBitVec (unpackSign (spec := .binary32) b)
  let e : Int := (ex.toNat : Int) - 150
  let u := UnpackedFloat.unpack .binary32 b
  have unfold_u : u =
      (if ex = -1#8 then (if mant = 0 then .infinity s else .notANumber)
       else if ex = 0 then
         if hm : mant = 0 then .zero s
         else .finite s mant.toNat (e+1) (by simpa [BitVec.toNat_pos, BitVec.pos_iff_ne_zero])
       else .finite s (1#1 ++ mant).toNat e (by simp)) := by rfl
  have expansion : UnpackedFloat.unpack .binary32 (BitVec.ofNat _ n) = _ := unfold_u
  simp only [FiniteFloat.widen, expansion]
  by_cases allOnes : ex = -1#8
  · have t := top.mp allOnes
    rw [ite_eq_left allOnes]
    by_cases hm : mant = 0
    · rw [ite_eq_left hm, t]; rfl
    · rw [ite_eq_right hm, t]; rfl
  · have finite : n / 2^23 % 256 < 255 := by have := mt top.mpr allOnes; omega
    rw [ite_eq_right allOnes, decide_eq_true finite]
    by_cases hz : ex = 0
    · by_cases hm : mant = 0
      · have bound := Rounding.pack_finite (.zero s) (Or.inl ⟨s,rfl⟩)
        rw [ite_eq_left hz, dite_eq_left hm]
        simp only [Option.bind_some, dite_eq_left bound, Option.isSome_some]
      · have pos : 0 < mant.toNat := by simpa [BitVec.toNat_pos, BitVec.pos_iff_ne_zero]
        have bound := rounded_finite s mant.toNat (e+1) pos (by omega) (by dsimp [e]; omega)
        rw [ite_eq_left hz, dite_eq_right hm]
        simp only [Option.bind_some, dite_eq_left bound, Option.isSome_some]
    · have bound := rounded_finite s (1#1 ++ mant).toNat e (by simp) (1#1 ++ mant).isLt (by dsimp [e]; omega)
      rw [ite_eq_right hz]
      simp only [Option.bind_some, dite_eq_left bound, Option.isSome_some]

end PackedFloat
