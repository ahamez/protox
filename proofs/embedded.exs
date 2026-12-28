Mix.install([
  {:lynx, "0.2.0"},
  {:protox, path: Path.expand("..", __DIR__)}
])

defmodule Protox.EmbeddedProof do
  import Lynx.Lean

  def verify do
    beam_dir = Path.join(System.tmp_dir!(), "protox-embedded-#{System.pid()}")
    File.mkdir!(beam_dir)

    try do
      verify(beam_dir)
    after
      Code.delete_path(beam_dir)
      File.rm_rf!(beam_dir)
    end
  end

  defp verify(beam_dir) do
    source = Path.join(__DIR__, "embedded/fixture.ex")

    {:ok, _, _} = Kernel.ParallelCompiler.compile_to_path([source], beam_dir, return_diagnostics: true)
    Code.prepend_path(beam_dir)

    fixture_modules = [FragmentAudit.Record, FragmentAudit.Item]

    suffixes =
      Map.new(fixture_modules, fn module ->
        {{module, :parse_key_value, 2}, ~LEAN"partial_fixpoint monotonicity by packed_monotonicity"}
      end)

    translation =
      Lynx.Translation.new(
        termination_suffixes: Map.put(suffixes, {Protox.Varint, :do_decode, 3}, ~LEAN"partial_fixpoint"),
        # The checked inputs use only known unpacked fields and single-byte
        # lengths. These cutoffs exclude error formatting and other wire paths.
        cutoffs: [
          {Protox.Decode, :parse_repeated_fixed32, 2},
          {Protox.Decode, :parse_key, 1},
          {Protox.Decode, :parse_unknown, 3},
          {Kernel.Utils, :raise, 1},
          {Protox.DecodingError, :new, 2},
          {Protox.IllegalTagError, :new, 0}
        ]
      )

    translation =
      Enum.reduce([Protox.Decode | fixture_modules], translation, fn module, translation ->
        # Translate the generated BEAM before Core inlining duplicates the recursive clauses.
        {:ok, {^module, [debug_info: {:debug_info_v1, backend, data}]}} =
          :beam_lib.chunks(:code.which(module), [:debug_info])

        {:ok, core} = backend.debug_info(:core_v1, module, data, [:no_copt])
        source = to_string(module.module_info(:compile)[:source])
        Lynx.Translation.add(translation, {source, core})
      end)

    files =
      translation
      |> Lynx.Translation.translate(FragmentAudit.Record, decode!: 1)
      |> Lynx.Translation.assemble()

    lean_dir = Path.expand("../Lean", Path.dirname(to_string(Lynx.module_info(:compile)[:source])))

    reports =
      Lynx.Commands.verify!(lean_dir, files,
        options: [maxRecDepth: 8192, maxHeartbeats: 8_000_000],
        prelude: Path.join(__DIR__, "packed_prelude"),
        postlude: Path.join(__DIR__, "embedded"),
        cache: false
      )

    for report <- reports do
      IO.puts("#{report.module} #{report.status}")

      for diagnostic <- report.diagnostics do
        IO.puts("#{diagnostic.file}:#{diagnostic[:line]} #{diagnostic.message}")
      end
    end

    Enum.all?(reports, &(&1.status == :ok))
  end
end

unless Protox.EmbeddedProof.verify(), do: System.halt(1)
