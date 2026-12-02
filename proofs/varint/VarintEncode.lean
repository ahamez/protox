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

-- Keep nested segment builders opaque until their inputs are known. Unfolding
-- Except.bind at each segment duplicates the remaining computation in the kernel.
private theorem bindOk {α β} (a : α) (f : α → Except Exception β) :
    (Except.ok a).bind f = f a := rfl

private theorem thenOk {α β} (a : α) (f : α → Except Exception β) :
    ((Except.ok a : Except Exception α) >>= f) = f a := rfl

theorem encoded (n : Nat) : «encode/1» (.integer n) = .ok (ofBits (wire n)) := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    split_fast_widths n
    all_goals
      rw [«encode/1».eq_def]
      simp (disch := omega) only [↓below, ↓above, shr, flag, seven, byte, Nat.reducePow,
        Int.reduceToNat, bindOk, thenOk, append_bits, List.nil_append,
        List.cons_append]
      try simp (disch := omega) only [ih, binary_bits _ (aligned _), bindOk, thenOk, append_bits,
        List.nil_append, List.cons_append]
      simp (disch := omega) only [byte_last, wire_small, wire_large, Nat.div_div_eq_div_mul,
        Nat.reduceMul, List.cons_append]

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
    split_fast_widths n
    case' neg => by_cases h : n < 2^63
    case' neg => by_cases h : n < 2^64
    all_goals
      rw [«append/2».eq_def]
      simp (disch := omega) only [↓below, ↓above, shr, flag, seven, byte, Nat.reducePow,
        Int.reduceToNat, bindOk, thenOk, append_bits, List.nil_append,
        List.cons_append, binary_bits acc ha]
      try simp (disch := omega) only [recur]
      simp (disch := omega) only [byte_last, wire_small, wire_large, Nat.div_div_eq_div_mul,
        Nat.reduceMul, List.append_assoc, List.cons_append]

end VarintWire
