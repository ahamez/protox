Mix.install([{:lynx, "0.2.0"}],
  system_env: [{"ELAN_TOOLCHAIN", "leanprover/lean4:v4.36.0"}]
)

source = Path.expand("../lib/protox/zigzag.ex", __DIR__)
beam_dir = Path.join(System.tmp_dir!(), "protox-zigzag-#{System.pid()}")
File.mkdir!(beam_dir)
System.at_exit(fn _ -> File.rm_rf!(beam_dir) end)
{:ok, [Protox.Zigzag], _} = Kernel.ParallelCompiler.compile_to_path([source], beam_dir, return_diagnostics: true)
Code.prepend_path(beam_dir)

ExUnit.start()

defmodule Protox.ZigzagProof do
  use ExUnit.Case, async: true
  use Lynx.Case

  alias Protox.Zigzag

  laws "ZigZag" do
    postlude "lean"

    law encode(n),
      requires: is_integer(n),
      expects: Zigzag.encode(n) === if(n >= 0, do: 2 * n, else: -2 * n - 1) and Zigzag.encode(n) >= 0,
      proof: ~LEAN"""
      open Lynx Erlang.erlang in
      cases n <;> simp [«encode:requires/1», «is_integer/1»] at requires
      rename_i n
      by_cases sign : 0 ≤ n <;>
        simp [«encode:ensures/1», ZigzagLaws.encode_integer, sign, Term.true, Term.false] <;> omega
      """

    law decode(u),
      requires: is_integer(u) and u >= 0,
      expects: Zigzag.decode(u) === if(rem(u, 2) === 0, do: div(u, 2), else: -div(u, 2) - 1),
      proof: ~LEAN"""
      open Lynx Erlang.erlang in
      cases u <;> simp [«decode:requires/1», «is_integer/1»] at requires
      rename_i u
      by_cases even : u % 2 = 0 <;>
        simp [«decode:ensures/1», ZigzagLaws.decode_integer u requires, requires, even, Term.true, Term.false]
      """

    law round_trip(n),
      requires: is_integer(n),
      expects: Zigzag.decode(Zigzag.encode(n)) === n,
      proof: ~LEAN"""
      open Lynx Erlang.erlang in
      cases n <;> simp [«round_trip:requires/1», «is_integer/1»] at requires
      rename_i n
      by_cases sign : 0 ≤ n
      · have valid : 0 ≤ 2 * n := by omega
        simp [«round_trip:ensures/1», ZigzagLaws.encode_integer, sign, ZigzagLaws.decode_integer _ valid]
      · have valid : 0 ≤ -2 * n - 1 := by omega
        have odd : (-2 * n - 1) % 2 ≠ 0 := by omega
        have inverse : -((-2 * n - 1) / 2) - 1 = n := by omega
        simp [«round_trip:ensures/1», ZigzagLaws.encode_integer, sign, ZigzagLaws.decode_integer _ valid, odd, inverse]
      """

    law signed_32_bound(u),
      requires: is_integer(u) and u >= 0 and u <= 4_294_967_295,
      expects: Zigzag.decode(u) >= -2_147_483_648 and Zigzag.decode(u) <= 2_147_483_647,
      proof: ~LEAN"""
      open Lynx Erlang.erlang in
      cases u <;> simp [«signed_32_bound:requires/1», «is_integer/1»] at requires
      rename_i u
      by_cases even : u % 2 = 0 <;>
        simp [«signed_32_bound:ensures/1», ZigzagLaws.decode_integer u requires.1, even] <;> omega
      """
  end
end
