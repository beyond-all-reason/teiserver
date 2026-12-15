# ==============================================================================
# Cache Lock & Deadlock Risk Analyzer (`scripts/analyze_cache_locks.exs`)
# ==============================================================================
#
# Analyzes compiled BEAM files (`_build/<env>/lib/teiserver/ebin/Elixir.Teiserver*.beam`)
# to build a static function-level call graph and report ConCache lock hazards:
#
#   - Unique Lock Sites: Distinct lock-acquiring call sites reachable from a
#                        function (each downstream helper is expanded once).
#   - IO_UNDER_LOCK    : A `get_or_store` / `fetch_or_store` / `update` callback
#                        reaches `Teiserver.Repo` or `Ecto.Repo`.
#   - LOCK_UNDER_TX    : A `Repo.transaction` / `Repo.transact` callback reaches a
#                        ConCache lock.
#   - NESTED_LOCK      : A lock-holding callback reaches another ConCache lock.
#   - LOOP_LOCKS       : A lock-acquiring call occurs inside `Enum.each/map/reduce`
#                        or `Task.async_stream` (1..N locks per call).
#   - Exposure         : Static reachability from entry points (HIGH / MED / LOW).
#
# Example 1: Print top 25 riskiest functions + Mermaid diagrams for the top 3
#   mix compile
#   mix run --no-start scripts/analyze_cache_locks.exs
#
# Example 2: Print top 999 riskiest functions + Mermaid diagrams for the top 3
#   mix compile
#   mix run --no-start scripts/analyze_cache_locks.exs --top 999
#
# Example 3: Verify the exact lock-site breakdown for a specific function
#   mix run --no-start scripts/analyze_cache_locks.exs \
#     --trace Teiserver.Account.UserCacheLib.recache_user/1
#
# Example 4: Generate a Mermaid `flowchart TD` for a specific function
#   mix run --no-start scripts/analyze_cache_locks.exs \
#     --mermaid Teiserver.Account.UserCacheLib.recache_user/1
# ==============================================================================

defmodule CacheLockAnalyzer do
  @moduledoc false

  alias Mix.Project

  # Treat both direct ConCache lock calls and CacheHelper/Teiserver lock wrappers
  # as leaf lock sinks so call-site multiplicity inside a function is preserved
  # without double-counting through wrappers.
  @lock_sinks MapSet.new([
                {ConCache, :put, 3},
                {ConCache, :delete, 2},
                {ConCache, :insert_new, 3},
                {ConCache, :update, 3},
                {ConCache, :get_or_store, 3},
                {ConCache, :fetch_or_store, 3},
                {ConCache, :isolated, 3},
                {ConCache, :isolated, 4},
                {Teiserver, :cache_get_or_store, 3},
                {Teiserver, :cache_delete, 2},
                {Teiserver, :cache_put, 3},
                {Teiserver, :cache_insert_new, 3},
                {Teiserver, :store_delete, 2},
                {Teiserver, :store_put, 3},
                {Teiserver, :store_insert_new, 3},
                {Teiserver, :store_update, 3},
                {Teiserver, :store_get_or_store, 3},
                {Teiserver.Helpers.CacheHelper, :cache_get_or_store, 3},
                {Teiserver.Helpers.CacheHelper, :cache_fetch_or_store, 3},
                {Teiserver.Helpers.CacheHelper, :cache_delete, 2},
                {Teiserver.Helpers.CacheHelper, :cache_put, 3},
                {Teiserver.Helpers.CacheHelper, :cache_insert_new, 3},
                {Teiserver.Helpers.CacheHelper, :cache_put_on_ok, 2},
                {Teiserver.Helpers.CacheHelper, :cache_put_on_ok, 3},
                {Teiserver.Helpers.CacheHelper, :cache_delete_on_ok, 2},
                {Teiserver.Helpers.CacheHelper, :cache_delete_on_ok, 3},
                {Teiserver.Helpers.CacheHelper, :store_delete, 2},
                {Teiserver.Helpers.CacheHelper, :store_put, 3},
                {Teiserver.Helpers.CacheHelper, :store_insert_new, 3},
                {Teiserver.Helpers.CacheHelper, :store_update, 3},
                {Teiserver.Helpers.CacheHelper, :store_get_or_store, 3}
              ])

  @lock_callback_callers MapSet.new([
                           {ConCache, :get_or_store, 3},
                           {ConCache, :fetch_or_store, 3},
                           {ConCache, :update, 3},
                           {Teiserver, :cache_get_or_store, 3},
                           {Teiserver, :store_get_or_store, 3},
                           {Teiserver, :store_update, 3},
                           {Teiserver.Helpers.CacheHelper, :cache_get_or_store, 3},
                           {Teiserver.Helpers.CacheHelper, :cache_fetch_or_store, 3},
                           {Teiserver.Helpers.CacheHelper, :store_get_or_store, 3},
                           {Teiserver.Helpers.CacheHelper, :store_update, 3}
                         ])

  @tx_callers MapSet.new([
                {Teiserver.Repo, :transaction, 1},
                {Teiserver.Repo, :transaction, 2},
                {Teiserver.Repo, :transact, 1},
                {Teiserver.Repo, :transact, 2}
              ])

  @loop_callers MapSet.new([
                  {Enum, :each, 2},
                  {Enum, :map, 2},
                  {Enum, :reduce, 3},
                  {Enum, :flat_map, 2},
                  {Task, :async_stream, 3},
                  {Task, :async_stream, 4}
                ])

  @repo_mods MapSet.new([Teiserver.Repo, Ecto.Repo])

  @excluded_report_mods MapSet.new([ConCache, Teiserver, Teiserver.Helpers.CacheHelper])

  def run(args) do
    {opts, _args, _invalid} =
      OptionParser.parse(args, switches: [mermaid: :string, trace: :string, top: :integer])

    top_n = opts[:top] || 25

    ebin_dir = Path.join([Project.build_path(), "lib", "teiserver", "ebin"])
    beam_pattern = Path.join(ebin_dir, "Elixir.Teiserver*.beam")
    beam_files = Path.wildcard(beam_pattern)

    if beam_files == [] do
      Mix.raise("No .beam files found in #{ebin_dir}. Run `mix compile` first.")
    end

    extracted = Enum.flat_map(beam_files, &extract_module_calls/1)
    metadata_by_mfa = Map.new(extracted)

    call_graph =
      Map.new(extracted, fn {mfa, fn_meta} ->
        {mfa, Map.keys(fn_meta.call_counts) |> MapSet.new()}
      end)

    reverse_graph = build_reverse_graph(call_graph)

    cond do
      opts[:trace] ->
        target = parse_mfa_string(opts[:trace])
        print_trace(target, metadata_by_mfa)

      opts[:mermaid] ->
        target = parse_mfa_string(opts[:mermaid])
        chain = emit_mermaid(target, call_graph, metadata_by_mfa)
        IO.puts("### Mermaid Call Chain: `#{format_mfa(target)}`
#{chain}
")

      true ->
        analyzed =
          Map.keys(call_graph)
          |> Enum.reject(fn {mod, _fun, _arity} -> MapSet.member?(@excluded_report_mods, mod) end)
          |> Enum.map(fn mfa ->
            {locks, loop_lock?} = count_locks(mfa, metadata_by_mfa)
            fn_meta = Map.fetch!(metadata_by_mfa, mfa)

            io_under_lock? = Enum.any?(fn_meta.lock_callbacks, &reaches_repo?(&1, call_graph))

            nested_lock? =
              Enum.any?(fn_meta.lock_callbacks, fn cb_mfa ->
                {cb_locks, _loop?} = count_locks(cb_mfa, metadata_by_mfa)
                cb_locks > 0
              end)

            lock_under_tx? =
              Enum.any?(fn_meta.tx_callbacks, fn tx_mfa ->
                {tx_locks, _loop?} = count_locks(tx_mfa, metadata_by_mfa)
                tx_locks > 0
              end)

            {exposure, entry_points} = classify_exposure(mfa, reverse_graph)

            hazards =
              []
              |> maybe_add(io_under_lock?, "IO_UNDER_LOCK")
              |> maybe_add(lock_under_tx?, "LOCK_UNDER_TX")
              |> maybe_add(nested_lock?, "NESTED_LOCK")
              |> maybe_add(loop_lock?, "LOOP_LOCKS")

            score = length(hazards) * 100 + locks * exposure_weight(exposure)

            %{
              mfa: mfa,
              locks: locks,
              hazards: hazards,
              exposure: exposure,
              entry_points: Enum.take(entry_points, 4),
              score: score
            }
          end)
          |> Enum.filter(fn row -> row.locks > 0 or row.hazards != [] end)
          |> Enum.sort_by(&{-&1.score, -&1.locks, inspect(&1.mfa)})

        print_markdown_table(Enum.take(analyzed, top_n))

        if analyzed != [] do
          IO.puts("\n### Mermaid Call Chains (Top 3 Hotspots)\n")

          analyzed
          |> Enum.take(3)
          |> Enum.map_join("\n", fn hotspot ->
            "#### `#{format_mfa(hotspot.mfa)}`
" <>
              emit_mermaid(hotspot.mfa, call_graph, metadata_by_mfa) <>
              "\n"
          end)
          |> IO.puts()
        end
    end
  end

  # --- BEAM Abstract Code Extraction ---

  defp extract_module_calls(beam_path) do
    beam_charlist = String.to_charlist(beam_path)

    case :beam_lib.chunks(beam_charlist, [:abstract_code]) do
      {:ok, {mod, abstract_code: {:raw_abstract_v1, forms}}} ->
        for {:function, _line, fun, arity, clauses} <- forms do
          mfa = {mod, fun, arity}

          fn_meta = %{
            call_counts: %{},
            loop_calls: MapSet.new(),
            lock_callbacks: [],
            tx_callbacks: [],
            lock_targets: []
          }

          fn_meta = walk_forms(clauses, mod, false, fn_meta)
          {mfa, fn_meta}
        end

      _other ->
        []
    end
  end

  defp walk_forms(list, mod, in_loop?, fn_meta) when is_list(list) do
    Enum.reduce(list, fn_meta, &walk_forms(&1, mod, in_loop?, &2))
  end

  defp walk_forms(
         {:call, _line,
          {:remote, _line2, {:atom, _line3, target_mod}, {:atom, _line4, target_fun}}, args},
         mod,
         in_loop?,
         fn_meta
       ) do
    target = {target_mod, target_fun, length(args)}
    fn_meta = record_call(fn_meta, target, in_loop?)
    fn_meta = maybe_record_lock_target(fn_meta, target, args)

    cond do
      MapSet.member?(@lock_callback_callers, target) ->
        callback_ast = Enum.at(args, 2)
        {callback_calls, fn_meta} = extract_callback_targets(callback_ast, mod, fn_meta)
        fn_meta = %{fn_meta | lock_callbacks: callback_calls ++ fn_meta.lock_callbacks}
        walk_forms(Enum.take(args, 2), mod, in_loop?, fn_meta)

      MapSet.member?(@tx_callers, target) ->
        callback_ast = Enum.at(args, 0)
        {callback_calls, fn_meta} = extract_callback_targets(callback_ast, mod, fn_meta)
        fn_meta = %{fn_meta | tx_callbacks: callback_calls ++ fn_meta.tx_callbacks}
        walk_forms(Enum.drop(args, 1), mod, in_loop?, fn_meta)

      MapSet.member?(@loop_callers, target) ->
        walk_forms(args, mod, true, fn_meta)

      true ->
        walk_forms(args, mod, in_loop?, fn_meta)
    end
  end

  defp walk_forms({:call, _line, {:atom, _line2, target_fun}, args}, mod, in_loop?, fn_meta) do
    target = {mod, target_fun, length(args)}
    fn_meta = record_call(fn_meta, target, in_loop?)
    walk_forms(args, mod, in_loop?, fn_meta)
  end

  defp walk_forms(
         {:fun, _line,
          {:function, {:atom, _line2, target_mod}, {:atom, _line3, target_fun},
           {:integer, _line4, arity}}},
         _mod,
         in_loop?,
         fn_meta
       ) do
    record_call(fn_meta, {target_mod, target_fun, arity}, in_loop?)
  end

  defp walk_forms({:fun, _line, {:function, target_fun, arity}}, mod, in_loop?, fn_meta)
       when is_atom(target_fun) and is_integer(arity) do
    record_call(fn_meta, {mod, target_fun, arity}, in_loop?)
  end

  defp walk_forms(tuple, mod, in_loop?, fn_meta) when is_tuple(tuple) do
    tuple
    |> Tuple.to_list()
    |> walk_forms(mod, in_loop?, fn_meta)
  end

  defp walk_forms(_other, _mod, _in_loop?, fn_meta) do
    fn_meta
  end

  defp extract_callback_targets(nil, _mod, fn_meta) do
    {[], fn_meta}
  end

  defp extract_callback_targets(callback_ast, mod, fn_meta) do
    cb_meta = %{
      call_counts: %{},
      loop_calls: MapSet.new(),
      lock_callbacks: [],
      tx_callbacks: [],
      lock_targets: []
    }

    cb_meta = walk_forms(callback_ast, mod, false, cb_meta)

    merged_counts =
      Map.merge(fn_meta.call_counts, cb_meta.call_counts, fn _callee, count1, count2 ->
        count1 + count2
      end)

    merged = %{
      fn_meta
      | call_counts: merged_counts,
        loop_calls: MapSet.union(fn_meta.loop_calls, cb_meta.loop_calls),
        lock_callbacks: cb_meta.lock_callbacks ++ fn_meta.lock_callbacks,
        tx_callbacks: cb_meta.tx_callbacks ++ fn_meta.tx_callbacks,
        lock_targets: cb_meta.lock_targets ++ fn_meta.lock_targets
    }

    {Map.keys(cb_meta.call_counts), merged}
  end

  defp maybe_record_lock_target(fn_meta, target, args) do
    if MapSet.member?(@lock_sinks, target) do
      arg_idx =
        case target do
          {Teiserver.Helpers.CacheHelper, fun, _arity}
          when fun in [:cache_put_on_ok, :cache_delete_on_ok] ->
            1

          _other ->
            0
        end

      case format_lock_arg(Enum.at(args, arg_idx)) do
        nil -> fn_meta
        label -> %{fn_meta | lock_targets: [label | fn_meta.lock_targets]}
      end
    else
      fn_meta
    end
  end

  defp format_lock_arg({:atom, _line, atom}) do
    inspect(atom)
  end

  defp format_lock_arg({:var, _line, var}) when is_atom(var) do
    var
    |> Atom.to_string()
    |> String.replace(~r/^_/, "")
    |> String.replace(~r/@\d+$/, "")
  end

  defp format_lock_arg(_other) do
    nil
  end

  defp record_call(fn_meta, target, in_loop?) do
    counts = Map.update(fn_meta.call_counts, target, 1, &(&1 + 1))
    fn_meta = %{fn_meta | call_counts: counts}

    if in_loop? do
      %{fn_meta | loop_calls: MapSet.put(fn_meta.loop_calls, target)}
    else
      fn_meta
    end
  end

  # --- DAG-Deduplicated Lock Counting ---

  defp count_locks(mfa, metadata_by_mfa) do
    {count, loop?, _visited} = do_count_locks(mfa, metadata_by_mfa, MapSet.new(), false)
    {count, loop?}
  end

  defp do_count_locks(mfa, metadata_by_mfa, visited, in_loop?) do
    if MapSet.member?(visited, mfa) do
      {0, false, visited}
    else
      visited = MapSet.put(visited, mfa)

      case Map.get(metadata_by_mfa, mfa) do
        nil ->
          {0, false, visited}

        fn_meta ->
          Enum.reduce(fn_meta.call_counts, {0, false, visited}, fn {callee, site_count},
                                                                   {sum, loop_acc, visited_acc} ->
            next_loop? = in_loop? or MapSet.member?(fn_meta.loop_calls, callee)

            if MapSet.member?(@lock_sinks, callee) do
              {sum + site_count, loop_acc or next_loop?, visited_acc}
            else
              {sub_count, sub_loop?, next_visited} =
                do_count_locks(callee, metadata_by_mfa, visited_acc, next_loop?)

              {sum + sub_count, loop_acc or sub_loop?, next_visited}
            end
          end)
      end
    end
  end

  # --- Verification Trace ---

  defp print_trace(root_mfa, metadata_by_mfa) do
    {total, loop?} = count_locks(root_mfa, metadata_by_mfa)

    IO.puts(
      "Trace for `#{format_mfa(root_mfa)}` (total unique lock sites: #{total}, loop?: #{loop?})
"
    )

    do_print_trace(root_mfa, metadata_by_mfa, MapSet.new(), 0)
  end

  defp do_print_trace(mfa, metadata_by_mfa, visited, depth) do
    indent = String.duplicate("  ", depth)
    visited = MapSet.put(visited, mfa)

    case Map.get(metadata_by_mfa, mfa) do
      nil ->
        visited

      fn_meta ->
        Enum.reduce(fn_meta.call_counts, visited, fn {callee, site_count}, visited_acc ->
          loop_tag =
            if MapSet.member?(fn_meta.loop_calls, callee) do
              " [LOOP]"
            else
              ""
            end

          cond do
            MapSet.member?(@lock_sinks, callee) ->
              IO.puts(
                "#{indent}- `#{format_mfa(callee)}` (x#{site_count}) [LOCK SINK]#{loop_tag}"
              )

              visited_acc

            MapSet.member?(visited_acc, callee) ->
              visited_acc

            true ->
              {sub_locks, _sub_loops} = count_locks(callee, metadata_by_mfa)

              if sub_locks > 0 do
                IO.puts("#{indent}- `#{format_mfa(callee)}` (#{sub_locks} lock sites)#{loop_tag}")
                do_print_trace(callee, metadata_by_mfa, visited_acc, depth + 1)
              else
                visited_acc
              end
          end
        end)
    end
  end

  # --- Repo & Exposure Analysis ---

  defp reaches_repo?(mfa, call_graph) do
    do_reaches_repo?(mfa, call_graph, MapSet.new())
  end

  defp do_reaches_repo?({mod, _fun, _arity} = mfa, call_graph, visited) do
    cond do
      MapSet.member?(@repo_mods, mod) ->
        true

      MapSet.member?(visited, mfa) ->
        false

      true ->
        visited = MapSet.put(visited, mfa)

        call_graph
        |> Map.get(mfa, MapSet.new())
        |> Enum.any?(&do_reaches_repo?(&1, call_graph, visited))
    end
  end

  defp build_reverse_graph(call_graph) do
    Enum.reduce(call_graph, %{}, fn {caller, callees}, rev_graph ->
      Enum.reduce(callees, rev_graph, fn callee, acc ->
        Map.update(acc, callee, MapSet.new([caller]), &MapSet.put(&1, caller))
      end)
    end)
  end

  defp classify_exposure(mfa, reverse_graph) do
    ancestors = collect_ancestors(mfa, reverse_graph, MapSet.new([mfa]))

    entry_points =
      ancestors
      |> Enum.filter(fn ancestor -> tier_for_module(elem(ancestor, 0)) != nil end)
      |> Enum.map(&{tier_for_module(elem(&1, 0)), format_mfa(&1)})
      |> Enum.uniq()

    highest_tier =
      cond do
        Enum.any?(entry_points, &(elem(&1, 0) == :high)) -> :high
        Enum.any?(entry_points, &(elem(&1, 0) == :med)) -> :med
        true -> :low
      end

    {highest_tier, Enum.map(entry_points, &elem(&1, 1))}
  end

  defp collect_ancestors(mfa, reverse_graph, visited) do
    callers = Map.get(reverse_graph, mfa, MapSet.new())

    Enum.reduce(callers, visited, fn caller, acc ->
      if MapSet.member?(acc, caller) do
        acc
      else
        collect_ancestors(caller, reverse_graph, MapSet.put(acc, caller))
      end
    end)
  end

  defp tier_for_module(mod) do
    name = Atom.to_string(mod)

    # arbitary selection chosen by AI, can be adjusted
    cond do
      String.contains?(name, "SpringTcpServer") or
        String.contains?(name, "Tachyon") or
        String.contains?(name, "TeiserverWeb.") or
        String.contains?(name, "Teiserver.Client") or
        String.contains?(name, "Teiserver.Lobby") or
          String.contains?(name, "Teiserver.Battle") ->
        :high

      String.contains?(name, "Task") or
        String.contains?(name, "Bridge") or
        String.contains?(name, "Discord") or
          String.contains?(name, "Server") ->
        :med

      String.contains?(name, "Startup") or
          String.contains?(name, "Mix.Tasks") ->
        :low

      true ->
        nil
    end
  end

  # arbitary weighting chosen by AI, can be adjusted
  defp exposure_weight(:high) do
    5
  end

  defp exposure_weight(:med) do
    2
  end

  defp exposure_weight(:low) do
    1
  end

  # --- Output & Mermaid ---

  defp print_markdown_table(rows) do
    IO.puts("## Cache Lock Risk Report\n")
    IO.puts("| Function | Exposure | Unique Lock Sites | Hazards | Sample Entry Points |")
    IO.puts("|---|---|---:|---|---|")

    Enum.each(rows, fn row ->
      hazards_str =
        if row.hazards == [] do
          "—"
        else
          Enum.join(row.hazards, ", ")
        end

      entry_points_str =
        if row.entry_points == [] do
          "—"
        else
          Enum.join(row.entry_points, "<br>")
        end

      IO.puts(
        "| `#{format_mfa(row.mfa)}` | **#{String.upcase(to_string(row.exposure))}** | #{row.locks} | #{hazards_str} | #{entry_points_str} |"
      )
    end)
  end

  defp emit_mermaid(root_mfa, call_graph, metadata_by_mfa) do
    {edges, nodes} = collect_lock_subgraph(root_mfa, call_graph, metadata_by_mfa, MapSet.new())

    node_defs =
      nodes
      |> Enum.map(fn mfa ->
        id = node_id(mfa)
        {locks, _loops} = count_locks(mfa, metadata_by_mfa)

        label =
          cond do
            MapSet.member?(@lock_sinks, mfa) ->
              "#{format_mfa(mfa)} [LOCK SINK]"

            locks == 1 ->
              case find_single_lock_target(mfa, metadata_by_mfa) do
                nil -> "#{format_mfa(mfa)} [1 lock]"
                target -> "#{format_mfa(mfa)} [lock #{target}]"
              end

            locks > 0 ->
              "#{format_mfa(mfa)} [#{locks} locks]"

            true ->
              format_mfa(mfa)
          end

        "    #{id}[\"#{label}\"]"
      end)
      |> Enum.uniq()
      |> Enum.join("\n")

    edge_defs =
      edges
      |> Enum.map(fn {from, to} -> "    #{node_id(from)} --> #{node_id(to)}" end)
      |> Enum.uniq()
      |> Enum.join("\n")

    """
    ```mermaid
    flowchart TD
    #{node_defs}
    #{edge_defs}
    ```
    """
  end

  defp collect_lock_subgraph(mfa, call_graph, metadata_by_mfa, visited) do
    if MapSet.member?(visited, mfa) or MapSet.member?(@lock_sinks, mfa) do
      {[], MapSet.new()}
    else
      visited = MapSet.put(visited, mfa)
      callees = Map.get(call_graph, mfa, MapSet.new())

      relevant_callees =
        Enum.filter(callees, fn callee ->
          MapSet.member?(@lock_sinks, callee) or elem(count_locks(callee, metadata_by_mfa), 0) > 0
        end)

      Enum.reduce(relevant_callees, {[], MapSet.new([mfa])}, fn callee, {edges_acc, nodes_acc} ->
        {sub_edges, sub_nodes} =
          collect_lock_subgraph(callee, call_graph, metadata_by_mfa, visited)

        {[{mfa, callee} | sub_edges] ++ edges_acc,
         MapSet.put(MapSet.union(nodes_acc, sub_nodes), callee)}
      end)
    end
  end

  defp find_single_lock_target(mfa, metadata_by_mfa) do
    {targets, _visited} = do_collect_lock_targets(mfa, metadata_by_mfa, MapSet.new())

    case Enum.uniq(targets) do
      [single] -> single
      _multiple -> nil
    end
  end

  defp do_collect_lock_targets(mfa, metadata_by_mfa, visited) do
    if MapSet.member?(visited, mfa) do
      {[], visited}
    else
      visited = MapSet.put(visited, mfa)

      case Map.get(metadata_by_mfa, mfa) do
        nil ->
          {[], visited}

        fn_meta ->
          Enum.reduce(fn_meta.call_counts, {fn_meta.lock_targets, visited}, fn {callee, _count},
                                                                               {acc, visited_acc} ->
            if MapSet.member?(@lock_sinks, callee) do
              {acc, visited_acc}
            else
              {sub_targets, next_visited} =
                do_collect_lock_targets(callee, metadata_by_mfa, visited_acc)

              {sub_targets ++ acc, next_visited}
            end
          end)
      end
    end
  end

  defp node_id(mfa) do
    "N_" <> (:erlang.phash2(mfa) |> Integer.to_string(16))
  end

  defp format_mfa({mod, fun, arity}) do
    short_mod = mod |> Atom.to_string() |> String.replace_prefix("Elixir.", "")
    "#{short_mod}.#{fun}/#{arity}"
  end

  defp parse_mfa_string(mfa_str) do
    [mod_fun, arity_str] = String.split(mfa_str, "/")
    parts = String.split(mod_fun, ".")
    {mod_parts, [fun_str]} = Enum.split(parts, length(parts) - 1)
    mod = String.to_existing_atom("Elixir." <> Enum.join(mod_parts, "."))
    fun = String.to_existing_atom(fun_str)
    {mod, fun, String.to_integer(arity_str)}
  end

  defp maybe_add(list, true, item) do
    [item | list]
  end

  defp maybe_add(list, false, _item) do
    list
  end
end

CacheLockAnalyzer.run(System.argv())
