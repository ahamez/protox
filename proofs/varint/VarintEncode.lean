module

public import VarintWire

public section
namespace VarintWire
open Lynx Lynx.Term.Bitstring Erlang.erlang Elixir.Protox.Varint

set_option maxRecDepth 8192
set_option maxHeartbeats 1400000

private theorem below {α} (n : Nat) (k : Int) (yes no : Unit → Except Exception α)
    (h : (n : Int) < k) : Lynx.Except.guard («</2» (.integer n) (.integer k)) yes no = yes () := by
  rw [guard_lt]; simp [h]

private theorem above {α} (n : Nat) (k : Int) (yes no : Unit → Except Exception α)
    (h : ¬ (n : Int) < k) : Lynx.Except.guard («</2» (.integer n) (.integer k)) yes no = no () := by
  rw [guard_lt]; simp [h]

theorem encoded (n : Nat) : «encode/1» (.integer n) = .ok (ofBits (wire n)) := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    by_cases h : n < 128
    case' neg => by_cases h : n < 16384
    case' neg => by_cases h : n < 2097152
    case' neg => by_cases h : n < 268435456
    case' neg => by_cases h : n < 34359738368
    case' neg => by_cases h : n < 4398046511104
    case' neg => by_cases h : n < 562949953421312
    case' neg => by_cases h : n < 72057594037927936
    all_goals
      rw [«encode/1».eq_def]
      simp (disch := omega) only [↓below, ↓above, shr, flag, seven, byte, Nat.reducePow,
        Int.reduceToNat, Except.bind, bind, Except.instMonad, append_bits, List.nil_append,
        List.cons_append]
      try simp (disch := omega) only [ih, binary_bits _ (aligned _), Except.bind, append_bits,
        List.nil_append, List.cons_append]
      simp (disch := omega) only [byte_last, wire_small, wire_large, Nat.div_div_eq_div_mul, Nat.reduceMul, List.cons_append]

theorem appended (n : Nat) (acc : List Bool) (ha : acc.length % 8 = 0) :
    «append/2» (ofBits acc) (.integer n) = .ok (ofBits (acc ++ wire n)) := by
  induction n using Nat.strongRecOn generalizing acc with
  | ind n ih =>
    have recur (large : 128 ≤ n) :
        «append/2» (ofBits (acc ++ true :: digit n)) (.integer (n / 128 : Nat)) =
          .ok (ofBits ((acc ++ true :: digit n) ++ wire (n / 128))) := by
      apply ih _ (by omega)
      simp only [List.length_append, List.length_cons, digit, integerBits_length]
      omega
    by_cases h : n < 128
    case' neg => by_cases h : n < 16384
    case' neg => by_cases h : n < 2097152
    case' neg => by_cases h : n < 268435456
    case' neg => by_cases h : n < 34359738368
    case' neg => by_cases h : n < 4398046511104
    case' neg => by_cases h : n < 562949953421312
    case' neg => by_cases h : n < 72057594037927936
    case' neg => by_cases h : n < 9223372036854775808
    case' neg => by_cases h : n < 18446744073709551616
    all_goals
      rw [«append/2».eq_def]
      simp (disch := omega) only [↓below, ↓above, shr, flag, seven, byte, Nat.reducePow,
        Int.reduceToNat, Except.bind, bind, Except.instMonad, append_bits, List.nil_append,
        List.cons_append, binary_bits acc ha]
      try simp (disch := omega) only [recur]
      simp (disch := omega) only [byte_last, wire_small, wire_large, Nat.div_div_eq_div_mul,
        Nat.reduceMul, List.append_assoc, List.cons_append]

end VarintWire
