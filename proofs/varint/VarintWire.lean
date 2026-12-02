module

public import Elixir.Protox.VarintProof

public section

namespace VarintWire

open Lynx Lynx.Term.Bitstring Erlang.erlang Elixir.Protox.Varint Elixir.Protox.VarintProof

-- Seven data bits in big-endian transmission order, following the continuation flag.
@[expose] def digit (n : Nat) := integerBits n 7 false

def wire (n : Nat) : List Bool :=
  if n < 128 then false :: digit n
  else true :: digit n ++ wire (n / 128)
termination_by n

theorem aligned (n : Nat) : (wire n).length % 8 = 0 := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    rw [wire]
    split
    · simp [digit]
    · simp [digit, ih (n / 128) (by omega), Nat.add_mod]

theorem binary_bits (bits : List Bool) (h : bits.length % 8 = 0) :
    binarySegment (ofBits bits) (.atom "all") 8 = .ok (ofBits bits) := by
  simp only [binarySegment, ofBits, pack_bitSize]
  simp [h]

theorem shift (n k : Nat) :
    «bsr/2» (.integer n) (.integer k) = .ok (.integer (n / 2^k : Nat)) := by
  simp [«bsr/2», Int.shiftRight_eq_div_pow, Int.natCast_ediv]

theorem byte_last (n : Nat) (h : n < 128) :
    integerBits n 8 false = false :: digit n := by
  rw [show 8 = 1 + 7 by decide, integerBits_add]
  have z : (n : Int) >>> 7 = 0 := by rw [Int.shiftRight_eq_div_pow]; omega
  rw [z]
  rfl

theorem byte_more (n : Nat) :
    integerBits ((128 + n % 128 : Nat) : Int) 8 false = true :: digit n := by
  rw [show 8 = 1 + 7 by decide, integerBits_add]
  have one : ((128 + n % 128 : Nat) : Int) >>> 7 = 1 := by rw [Int.shiftRight_eq_div_pow]; omega
  rw [one]
  congr 1
  unfold digit
  have eqbits (v : Nat) :
      integerBits (v % 128 : Nat) 7 false = integerBits v 7 false := by
    have h := integerBits_decodeInteger (integerBits v 7 false)
    simpa [decodeInteger_integerBits] using h
  rw [← eqbits (128 + n % 128), ← eqbits n]
  simp
  rfl

theorem byte (i : Int) :
    integerSegment (.integer i) (.integer 8) 1 false = .ok (ofBits (integerBits i 8 false)) :=
  integerSegment_bits i 8

theorem reference (n : Nat) : «canonical/1» (.integer n) = .ok (ofBits (wire n)) := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    rw [«canonical/1».eq_def, wire]
    by_cases small : n < 128
    · have h : (n : Int) < 128 := by omega
      simp [small, h, byte, byte_last n small]
    · have recur := ih (n / 128) (by omega)
      have h : ¬ (n : Int) < 128 := by omega
      have recur' : «canonical/1» (.integer ((n : Int) / 128)) = .ok (ofBits (wire (n / 128))) := by
        simpa [Int.natCast_ediv] using recur
      have more : integerBits (128 + (n : Int) % 128) 8 false = true :: digit n := by
        simpa [Int.natCast_emod] using byte_more n
      simp [small, h, recur', binary_bits _ (aligned _), Except.bind, append_bits, byte, more]

-- Both production fast paths unroll the first eight widths. The last case
-- remains unbounded and is handled by the relevant recursion invariant.
macro "split_fast_widths " n:term : tactic => `(tactic| (
  by_cases h : $n < 2^7
  case' neg => by_cases h : $n < 2^14
  case' neg => by_cases h : $n < 2^21
  case' neg => by_cases h : $n < 2^28
  case' neg => by_cases h : $n < 2^35
  case' neg => by_cases h : $n < 2^42
  case' neg => by_cases h : $n < 2^49
  case' neg => by_cases h : $n < 2^56))

theorem guard_lt {α} (n : Nat) (k : Int) (yes no : Unit → Except Exception α) :
    Lynx.Except.guard («</2» (.integer n) (.integer k)) yes no =
      (if (n : Int) < k then yes () else no ()) := by
  by_cases h : (n : Int) < k <;> simp [h]

theorem seven (n : Nat) :
    integerSegment (.integer n) (.integer 7) 1 false = .ok (ofBits (digit n)) :=
  integerSegment_bits _ 7

theorem flag : integerSegment (.integer 1) (.integer 1) 1 false = .ok (ofBits [true]) := rfl

theorem shr (n : Nat) (k : Int) (h : 0 ≤ k) :
    «bsr/2» (.integer n) (.integer k) = .ok (.integer (n / 2^k.toNat : Nat)) := by
  obtain ⟨k, rfl⟩ := Int.eq_ofNat_of_zero_le h
  exact shift _ _

theorem wire_small (n : Nat) (h : n < 128) : wire n = false :: digit n := by rw [wire]; simp [h]

theorem wire_large (n : Nat) (h : 128 ≤ n) : wire n = true :: digit n ++ wire (n / 128) := by
  rw [wire]; simp [show ¬ n < 128 by omega]

theorem binary_representation (b : Term) (h : «is_binary/1» b = .ok Term.true) :
    ∃ bits : List Bool, bits.length % 8 = 0 ∧ b = ofBits bits := by
  cases b <;> simp [«is_binary/1»] at h
  rename_i bytes last valid
  cases last with
  | mk v bound =>
    cases v with
    | zero =>
      exact ⟨toBits bytes 0, by simp [toBits_length_aligned], (ofBits_toBits_aligned bytes).symm⟩
    | succ k => simp at h

end VarintWire
