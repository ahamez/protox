module

public import Elixir.Protox.Zigzag

public section

namespace ZigzagLaws

open Lynx Erlang.erlang Elixir.Protox.Zigzag

theorem encode_integer (n : Int) :
    «encode/1» (.integer n) = .ok (.integer (if 0 ≤ n then 2 * n else -2 * n - 1)) := by
  by_cases sign : 0 ≤ n <;> simp [«encode/1», sign, Int.mul_comm]

theorem decode_integer (u : Int) (nonnegative : 0 ≤ u) :
    «decode/1» (.integer u) = .ok (.integer (if u % 2 = 0 then u / 2 else -(u / 2) - 1)) := by
  have mask : «band/2» (.integer u) (.integer 1) = .ok (.integer (u % 2)) :=
    «band/2_mask» u 1 nonnegative
  by_cases even : u % 2 = 0 <;>
    simp [«decode/1», mask, even, «bsr/2», Int.shiftRight_eq_div_pow] <;> omega

end ZigzagLaws
