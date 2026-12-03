module

public import Lynx.Term.Bitstring

@[expose] public section

namespace PackedFloat
open Lynx.Term.Bitstring

abbrev Byte := Fin 256

def byteBits (b : Byte) := integerBits b.val 8 false

def wire (bytes : List Byte) := bytes.flatMap byteBits

theorem wire_length (bytes : List Byte) : (wire bytes).length = bytes.length * 8 := by
  induction bytes with
  | nil => rfl
  | cons b bs ih =>
    simp [wire, byteBits] at ih ⊢
    omega

private def weight (n : Nat) (p : Bool × Nat) :=
  if p.1 then 2^(p.2/8*8 + (min 8 (n - p.2/8*8) - 1 - p.2%8)) else 0

private theorem to_sum (n : Nat) (ps : List (Bool × Nat)) (acc : Nat) :
    ps.foldl (fun a (bit,i) => if bit then a + 2^(i/8*8 + (min 8 (n-i/8*8)-1-i%8)) else a) acc =
      acc + (ps.map (weight n)).sum := by
  induction ps generalizing acc with
  | nil => simp
  | cons p ps ih => cases p with
    | mk bit i => cases bit <;> simp [weight, ih, Nat.add_assoc]

private theorem byte_sum (b : Byte) :
    (((byteBits b).zipIdx).map (fun p => if p.1 then 2^(7-p.2) else 0)).sum = b.val := by
  revert b
  decide +kernel

private theorem scale_sum (k : Nat) (f : α → Nat) (xs : List α) :
    k * (xs.map f).sum = (xs.map (fun x => k * f x)).sum := by
  induction xs <;> simp [*, Nat.mul_add]

private theorem chunk (b : Byte) (offset n : Nat) (aligned : offset % 8 = 0)
    (room : offset+8 ≤ n) :
    (((byteBits b).zipIdx offset).map (weight n)).sum = 2^offset*b.val := by
  rw [List.zipIdx_eq_map_add, List.map_map, ← byte_sum b, scale_sum]
  congr 1
  apply List.map_congr_left
  intro p hp
  have bound : p.2 < 8 := by
    have := List.mem_map_of_mem (f := Prod.snd) hp
    simpa [List.zipIdx_map_snd, byteBits] using this
  have idx : (offset+p.2)/8*8 = offset := by omega
  have rem : (offset+p.2)%8 = p.2 := by omega
  simp only [Function.comp_apply, weight, idx, rem, Nat.min_eq_left (by omega : 8 ≤ n-offset)]
  cases p.1 <;> simp [Nat.pow_add]

def little : List Byte → Nat
  | [] => 0
  | b :: bs => b.val + 256 * little bs

private theorem sum_wire (bytes : List Byte) (offset n : Nat) (aligned : offset%8=0)
    (room : offset + (wire bytes).length ≤ n) :
    (((wire bytes).zipIdx offset).map (weight n)).sum = 2^offset * little bytes := by
  induction bytes generalizing offset with
  | nil => simp [wire,little]
  | cons b bs ih =>
    change offset + (byteBits b ++ wire bs).length ≤ n at room
    have len : (byteBits b).length = 8 := integerBits_length .. 
    simp only [List.length_append, len] at room
    change (((byteBits b ++ wire bs).zipIdx offset).map _).sum = _
    rw [List.zipIdx_append, List.map_append, List.sum_append, chunk b offset n aligned (by omega),
      len, ih (offset+8) (by omega) (by omega), Nat.pow_add]
    simp [little, Nat.mul_add, Nat.mul_assoc]

theorem decode_little (bs : List Byte) : decodeInteger (wire bs) true = little bs := by
  simp only [decodeInteger, ite_true]
  rw [to_sum, Nat.zero_add, sum_wire bs 0 _ (by decide) (by omega)]
  simp

-- Concatenating two transmission-order fields is base-two positional notation.
theorem decode_append (a b : List Bool) :
    decodeInteger (a ++ b) false = decodeInteger a false * 2^b.length + decodeInteger b false := by
  let step := fun (n : Nat) (bit : Bool) => n*2 + if bit then 1 else 0
  have shift (xs : List Bool) (x y : Nat) :
      xs.foldl step (x+y) = x*2^xs.length + xs.foldl step y := by
    induction xs generalizing x y with
    | nil => simp
    | cons h t ih =>
      simp only [List.foldl_cons, List.length_cons, Nat.pow_succ]
      rw [show step (x+y) h = x*2 + step y h by simp [step, Nat.add_mul, Nat.add_assoc],
        ih, Nat.mul_right_comm, Nat.mul_assoc]
  change (a ++ b).foldl step 0 = _
  rw [List.foldl_append]
  exact shift b (a.foldl step 0) 0

theorem decode_byte (b : Byte) : decodeInteger (byteBits b) false = b.val := by
  rw [byteBits, decodeInteger_integerBits, Nat.mod_eq_of_lt b.isLt]

theorem little_lt (bs : List Byte) : little bs < 2^(8*bs.length) := by
  induction bs with
  | nil => decide
  | cons b bs ih =>
    have := b.isLt
    simp only [little, List.length_cons, Nat.mul_add, Nat.mul_one, Nat.pow_add]
    omega

-- Any byte-aligned bitstring can be decomposed into its transmission-order bytes.
theorem split_bytes (bits : List Bool) (aligned : bits.length % 8 = 0) :
    ∃ bs : List Byte, wire bs = bits := by
  by_cases h : bits = []
  · exact ⟨[], h.symm⟩
  have enough : 8 ≤ bits.length := by have := List.length_pos_iff.mpr h; omega
  have size : (bits.take 8).length = 8 := by simp [Nat.min_eq_left enough]
  have lt := decodeInteger_lt (bits.take 8)
  rw [size] at lt
  obtain ⟨rest, hr⟩ := split_bytes (bits.drop 8) (by simp; omega)
  refine ⟨⟨decodeInteger (bits.take 8) false, lt⟩ :: rest, ?_⟩
  change integerBits _ 8 false ++ wire rest = _
  have eq := integerBits_decodeInteger (bits.take 8)
  rw [size] at eq
  rw [eq, hr, List.take_append_drop]
termination_by bits.length
decreasing_by simp only [List.length_drop]; omega

theorem little_append (xs ys : List Byte) :
    little (xs ++ ys) = little xs + 2^(8*xs.length) * little ys := by
  induction xs with
  | nil => simp [little]
  | cons b xs ih =>
    simp [little, ih, Nat.mul_add, Nat.pow_add, Nat.mul_assoc, Nat.add_assoc,
      Nat.mul_comm]

inductive Kind where | single | double

def Kind.width : Kind → Nat | .single => 32 | .double => 64
def Kind.lowBytes : Kind → Nat | .single => 2 | .double => 6
def Kind.fracBits : Kind → Nat | .single => 7 | .double => 4

structure Field (k : Kind) where
  low : List Byte
  size : low.length = k.lowBytes
  penult : Byte
  last : Byte

namespace Field

def bits {k : Kind} (w : Field k) := wire (w.low ++ [w.penult, w.last])
def big {k : Kind} (w : Field k) := decodeInteger w.bits false
def raw {k : Kind} (w : Field k) := decodeInteger w.bits true

def expLo {k : Kind} (w : Field k) := w.penult.val / 2^k.fracBits
def expHi {k : Kind} (w : Field k) := w.last.val % 128

def special {k : Kind} (w : Field k) : Prop :=
  w.expLo = 2^(8-k.fracBits)-1 ∧ w.expHi = 127

theorem bits_length {k : Kind} (w : Field k) : w.bits.length = k.width := by
  simp only [bits, wire_length, List.length_append, w.size]
  cases k <;> rfl

theorem big_value {k : Kind} (w : Field k) :
    w.big = decodeInteger (wire w.low) false * 65536 + w.penult.val * 256 + w.last.val := by
  unfold big bits
  rw [show wire (w.low ++ [w.penult, w.last]) = wire w.low ++ (byteBits w.penult ++ byteBits w.last) by simp [wire]]
  simp [decode_append, byteBits, decodeInteger_integerBits, Nat.mod_eq_of_lt w.penult.isLt,
    Nat.mod_eq_of_lt w.last.isLt, Nat.add_assoc]

theorem raw_value {k : Kind} (w : Field k) :
    w.raw = little w.low + 2^(8*k.lowBytes) * (w.penult.val + 256*w.last.val) := by
  simp [raw, bits, decode_little, little_append, w.size, little]

theorem single_exponent (w : Field .single) : w.raw / 2^23 % 256 = 255 ↔ w.special := by
  have bound := little_lt w.low
  rw [w.size] at bound
  change little w.low < 65536 at bound
  have := w.penult.isLt
  have := w.last.isLt
  rw [raw_value]
  change (_ + 65536 * (_ + 256*_)) / 8388608 % 256 = 255 ↔
    w.penult.val / 128 = 1 ∧ w.last.val % 128 = 127
  omega

theorem double_exponent (w : Field .double) : w.raw / 2^52 % 2048 = 2047 ↔ w.special := by
  have bound := little_lt w.low
  rw [w.size] at bound
  change little w.low < 2^48 at bound
  have := w.penult.isLt
  have := w.last.isLt
  rw [raw_value]
  change (_ + 281474976710656 * (_ + 256*_)) / 4503599627370496 % 2048 = 2047 ↔
    w.penult.val / 16 = 15 ∧ w.last.val % 128 = 127
  omega

end Field
end PackedFloat
