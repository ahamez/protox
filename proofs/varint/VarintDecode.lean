module

public import VarintWire

public section

namespace VarintWire
open Lynx Lynx.Term.Bitstring Erlang.erlang Elixir.Protox.Varint

private theorem read_flag (b : Bool) (xs : List Bool) :
    matchInteger (ofBits (b :: xs)) (.integer 1) 1 false false =
      some (.integer (if b then 1 else 0), ofBits xs) := by
  cases b <;> apply matchInteger_prefix [_] xs

private theorem read_digit (n : Nat) (xs : List Bool) :
    matchInteger (ofBits (digit n ++ xs)) (.integer 7) 1 false false =
      some (.integer (n % 128 : Nat), ofBits xs) := by
  simpa [digit, decodeInteger_integerBits] using matchInteger_prefix (digit n) xs

private theorem read_tail (xs : List Bool) (h : xs.length % 8 = 0) :
    matchTail (ofBits xs) (.atom "all") 8 = true := by
  simp only [matchTail, ofBits, pack_bitSize]
  simp [h]

private theorem disjoint (a digit shift : Nat) (h : a < 2^shift) :
    (a ||| (digit <<< shift)) = a + digit * 2^shift := by
  rw [Nat.or_comm, ← Nat.shiftLeft_add_eq_or_of_lt h, Nat.shiftLeft_eq, Nat.add_comm]

private theorem left_shift (d s : Nat) :
    «bsl/2» (.integer d) (.integer s) = .ok (.integer (d <<< s : Nat)) := rfl

private theorem combine (a d s : Nat) (h : a < 2 ^ s) :
    «bor/2» (.integer a) (.integer (d <<< s : Nat)) = .ok (.integer (a + d * 2^s : Nat)) := by
  change (Except.ok (Term.integer ((a ||| (d <<< s) : Nat) : Int)) : Except Exception Term) = _
  rw [disjoint _ _ _ h]

private theorem fallback (n a s : Nat) (tail : List Bool)
    (ht : tail.length % 8 = 0) (ha : a < 2^s) :
    «do_decode/3» (.integer a) (.integer s) (ofBits (wire n ++ tail)) =
      .ok (.tuple #[.integer (a + n * 2^s : Nat), ofBits tail]) := by
  induction n using Nat.strongRecOn generalizing a s with
  | ind n ih =>
    rw [«do_decode/3».eq_def]
    by_cases small : n < 128
    · simp [-Int.natCast_shiftLeft, -Int.natCast_emod, wire_small n small, read_flag, read_digit, read_tail _ ht, Nat.mod_eq_of_lt small,
        left_shift, combine _ _ _ ha]
    · have large : 128 ≤ n := by omega
      have ha' : a + n % 128 * 2^s < 2^(s+7) := by
        rw [Nat.pow_add]
        have := Nat.mul_le_mul_right (2^s) (show n % 128 ≤ 127 by omega)
        omega
      have body := ih (n/128) (by omega) (a + n%128 * 2^s) (s+7) ha'
      have total : a + n % 128 * 2^s + n / 128 * 2^(s+7) = a + n * 2^s := by
        rw [Nat.pow_add, Nat.mul_comm (2^s), ← Nat.mul_assoc, Nat.add_assoc, ← Nat.add_mul]
        congr 2
        omega
      simp only [total] at body
      simp [-Int.natCast_shiftLeft, -Int.natCast_emod, wire_large n large, List.append_assoc, read_flag, read_digit, read_tail, aligned,
        ht, Nat.add_mod, left_shift, combine _ _ _ ha] at body ⊢
      exact body

private theorem left_shift_literal (n : Nat) (k : Int) (h : 0 ≤ k) :
    «bsl/2» (.integer n) (.integer k) = .ok (.integer (n <<< k.toNat : Nat)) := by
  obtain ⟨k, rfl⟩ := Int.eq_ofNat_of_zero_le h
  rfl

-- Core Erlang checks a literal flag at each generated clause. Reduce a failed
-- literal match before simplifying the remaining clauses.
private theorem reject_one {α : Type} (yes : Unit → α) (no : Term → α) :
    «do_decode/3».match_4 (fun _ => α) (.integer 1) yes no = no (.integer 1) := rfl

set_option maxRecDepth 8192
set_option maxHeartbeats 8000000

theorem decoded (n : Nat) (tail : List Bool) (ht : tail.length % 8 = 0) :
    «decode/1» (ofBits (wire n ++ tail)) = .ok (.tuple #[.integer n, ofBits tail]) := by
  have slow := fallback n 0 0 tail ht (by decide)
  simp only [Nat.pow_zero, Nat.mul_one, Nat.zero_add] at slow
  by_cases h1 : n < 128
  case' neg => by_cases h2 : n < 16384
  case' neg => by_cases h3 : n < 2097152
  case' neg => by_cases h4 : n < 268435456
  case' neg => by_cases h5 : n < 34359738368
  case' neg => by_cases h6 : n < 4398046511104
  case' neg => by_cases h7 : n < 562949953421312
  case' neg => by_cases h8 : n < 72057594037927936
  all_goals
    generalize shape : wire n ++ tail = xs at slow ⊢
    simp (disch := omega) only [wire_small, wire_large, Nat.div_div_eq_div_mul, Nat.reduceMul,
      List.append_assoc, List.cons_append] at shape
    subst xs
    rw [«decode/1»]
    simp (disch := omega) only [read_flag, read_digit, read_tail _ ht,
      Bool.false_eq_true, ite_false, ite_true, extract_some, ↓reject_one, left_shift_literal,
      Int.reduceToNat, bind, Except.bind, pure, Except.pure,
      combine, Nat.reducePow, Nat.mod_eq_of_lt]
    try exact slow
    all_goals congr 8 <;> omega

end VarintWire
