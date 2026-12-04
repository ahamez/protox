Mix.install([{:lynx, "0.2.0"}])

sources =
  Enum.map(
    ~w(errors.ex string.ex float.ex wire_types.ex zigzag.ex varint/decode_clauses.ex varint.ex decode.ex),
    &Path.expand("../lib/protox/#{&1}", __DIR__)
  )

beam_dir = Path.join(System.tmp_dir!(), "protox-packed-#{System.pid()}")
File.mkdir!(beam_dir)
System.at_exit(fn _ -> File.rm_rf!(beam_dir) end)
{:ok, _, _} = Kernel.ParallelCompiler.compile_to_path(sources, beam_dir, return_diagnostics: true)
Code.prepend_path(beam_dir)

defmodule Protox.PackedProof do
  import Lynx.Lean

  def verify(family) do
    module = Protox.Decode
    source = Path.expand("../lib/protox/decode.ex", __DIR__)

    # Request pre-optimization Core Erlang from the production BEAM. Inlining
    # duplicates the entire packed loop inside each recursive branch.
    {:ok, {^module, [debug_info: {:debug_info_v1, backend, data}]}} =
      :beam_lib.chunks(:code.which(module), [:debug_info])

    {:ok, core} = backend.debug_info(:core_v1, module, data, [:no_copt])
    varint_suffix = %{{Protox.Varint, :do_decode, 3} => ~LEAN"partial_fixpoint"}

    {types, extra_suffixes} =
      case family do
        "packed" -> {[:uint32, :uint64], varint_suffix}
        "signed" -> {[:int32, :int64, :sint32, :sint64], varint_suffix}
        "float" -> {[:float, :double], %{}}
        "fixed" -> {[:fixed32, :fixed64, :sfixed32, :sfixed64], %{}}
      end

    repeated = for type <- types, do: {:"parse_repeated_#{type}", 2}
    scalar = for type <- types, do: {:"parse_#{type}", 1}

    suffixes =
      Map.new(repeated, fn {name, arity} ->
        {{module, name, arity}, ~LEAN"partial_fixpoint monotonicity by packed_monotonicity"}
      end)

    files =
      [
        termination_suffixes: Map.merge(suffixes, extra_suffixes),
        cutoffs: [{Kernel.Utils, :raise, 1}, {Protox.DecodingError, :new, 2}]
      ]
      |> Lynx.Translation.new()
      |> Lynx.Translation.add({source, core})
      |> Lynx.Translation.translate(module, repeated ++ scalar)
      |> Lynx.Translation.assemble()

    lean_dir = Path.expand("../Lean", Path.dirname(to_string(Lynx.module_info(:compile)[:source])))

    reports =
      Lynx.Commands.verify!(lean_dir, files,
        options: [maxRecDepth: 8192, maxHeartbeats: 4_000_000],
        prelude: Path.join(__DIR__, "packed_prelude"),
        postlude: Path.join(__DIR__, family),
        cache: false,
        debug: :lean,
        debug_dir: "tmp/#{family}-laws"
      )

    for report <- reports do
      IO.puts("#{report.module} #{report.status}")

      for diagnostic <- report.diagnostics do
        IO.puts("#{diagnostic.file}:#{diagnostic[:line]} #{diagnostic.message}")
      end
    end

    if !Enum.all?(reports, &(&1.status == :ok)), do: System.halt(1)
  end
end

Protox.PackedProof.verify(List.first(System.argv()) || "packed")
