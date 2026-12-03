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

  def verify() do
    module = Protox.Decode
    source = Path.expand("../lib/protox/decode.ex", __DIR__)

    # Request pre-optimization Core Erlang from the production BEAM. Inlining
    # duplicates the entire packed loop inside each recursive branch.
    {:ok, {^module, [debug_info: {:debug_info_v1, backend, data}]}} =
      :beam_lib.chunks(:code.which(module), [:debug_info])

    {:ok, core} = backend.debug_info(:core_v1, module, data, [:no_copt])
    roots = [parse_repeated_uint32: 2, parse_repeated_uint64: 2, parse_uint32: 1, parse_uint64: 1]

    files =
      [
        termination_suffixes: %{
          {module, :parse_repeated_uint32, 2} => ~LEAN"partial_fixpoint monotonicity by packed_monotonicity",
          {module, :parse_repeated_uint64, 2} => ~LEAN"partial_fixpoint monotonicity by packed_monotonicity",
          {Protox.Varint, :do_decode, 3} => ~LEAN"partial_fixpoint"
        },
        cutoffs: [{Kernel.Utils, :raise, 1}, {Protox.DecodingError, :new, 2}]
      ]
      |> Lynx.Translation.new()
      |> Lynx.Translation.add({source, core})
      |> Lynx.Translation.translate(module, roots)
      |> Lynx.Translation.assemble()

    lean_dir = Path.expand("../Lean", Path.dirname(to_string(Lynx.module_info(:compile)[:source])))

    reports =
      Lynx.Commands.verify!(lean_dir, files,
        options: [maxRecDepth: 8192, maxHeartbeats: 4_000_000],
        prelude: Path.join(__DIR__, "packed_prelude"),
        postlude: Path.join(__DIR__, "packed"),
        cache: false,
        debug: :lean,
        debug_dir: "tmp/packed-laws"
      )

    for report <- reports do
      IO.puts("#{report.module} #{report.status}")
      for diagnostic <- report.diagnostics, do: IO.puts(diagnostic.message)
    end

    if !Enum.all?(reports, &(&1.status == :ok)), do: System.halt(1)
  end
end

Protox.PackedProof.verify()
