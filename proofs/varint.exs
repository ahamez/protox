Mix.install([{:lynx, "0.2.0"}])

sources = Enum.map(~w(errors.ex varint/decode_clauses.ex varint.ex), &Path.expand("../lib/protox/#{&1}", __DIR__))
beam_dir = Path.join(System.tmp_dir!(), "protox-varint-#{System.pid()}")
File.mkdir!(beam_dir)
System.at_exit(fn _ -> File.rm_rf!(beam_dir) end)
{:ok, _, _} = Kernel.ParallelCompiler.compile_to_path(sources, beam_dir, return_diagnostics: true)
Code.prepend_path(beam_dir)

ExUnit.start()

defmodule Protox.VarintProof do
  use ExUnit.Case, async: true
  use Lynx.Case

  alias Protox.Varint

  def canonical(n) when n < 128, do: <<n>>
  def canonical(n), do: <<128 + rem(n, 128), canonical(div(n, 128))::binary>>

  @tag timeout: :timer.minutes(10)
  laws "varints" do
    postlude "varint"

    termination_suffix &__MODULE__.canonical/1, ~LEAN"partial_fixpoint"
    termination_suffix &Varint.encode/1, ~LEAN"partial_fixpoint"
    termination_suffix &Varint.append/2, ~LEAN"partial_fixpoint"
    termination_suffix &Varint.do_decode/3, ~LEAN"partial_fixpoint"
    # A canonical encoding always takes a successful decoder clause.
    cutoff &Kernel.Utils.raise/1
    cutoff &Protox.DecodingError.new/2

    law canonical_encoding(n),
      requires: is_integer(n) and n >= 0,
      expects: Varint.encode(n) === canonical(n),
      proof: ~LEAN"""
      open Lynx Lynx.Term.Bitstring Erlang.erlang VarintWire in
      cases n <;> simp [«canonical_encoding:requires/1», «is_integer/1»] at requires
      obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le requires
      simp [«canonical_encoding:ensures/1», encoded, reference]
      """

    law round_trip(n, tail),
      requires: is_integer(n) and n >= 0 and is_binary(tail),
      expects: Varint.decode(Varint.encode(n) <> tail) === {n, tail},
      proof: ~LEAN"""
      open Lynx Lynx.Term.Bitstring Erlang.erlang VarintWire in
      cases n <;> simp [«round_trip:requires/2», «is_integer/1»] at requires
      obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le requires.1
      obtain ⟨bits, alignedBits, rfl⟩ := binary_representation tail requires.2
      simp [«round_trip:ensures/2», encoded, binary_bits _ (aligned _), binary_bits bits alignedBits,
        Except.bind, append_bits, decoded n bits alignedBits]
      """

    law append_equivalence(n, acc),
      requires: is_integer(n) and n >= 0 and is_binary(acc),
      expects: Varint.append(acc, n) === acc <> Varint.encode(n),
      proof: ~LEAN"""
      open Lynx Lynx.Term.Bitstring Erlang.erlang VarintWire in
      cases n <;> simp [«append_equivalence:requires/2», «is_integer/1»] at requires
      obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le requires.1
      obtain ⟨bits, alignedBits, rfl⟩ := binary_representation acc requires.2
      simp [«append_equivalence:ensures/2», encoded, binary_bits _ (aligned _), binary_bits bits alignedBits,
        Except.bind, append_bits, appended n bits alignedBits]
      """
  end
end
