# What the ported wasm_builder calls from package:collection (dart-lang/core pkgs/collection at
# be0b1531, the SDK's DEPS core_rev), a dependency outside the pinned SDK: ported line for line,
# each function naming its source.

"""
    strongly_connected_components(graph) -> Vector{LinkedHashSet{T}}

The strongly connected components of `graph`, in topological order, by Tarjan's algorithm: every
vertex is a key of `graph`, its edges the key's set. package:collection's
`stronglyConnectedComponents` (pkgs/collection/lib/src/functions.dart:176), which wasm_builder's
types.dart:246 calls to form the rec groups.
"""
@quarantine pin"precedent(dart: pkg/kernel/lib/util/graph.dart:46 computeStrongComponents)" "the strongly connected components of a graph in Tarjan's order, as kernel's computeStrongComponents finds them in the pinned SDK, and as package:collection's stronglyConnectedComponents (dart-lang/core be0b1531 pkgs/collection/lib/src/functions.dart:176), which wasm_builder's types.dart:246 calls, finds them outside it; Julia differs: Base has no graph algorithms, so the graph is WasmTarget's insertion-ordered map of sets and each component an insertion-ordered set" Base.IdDict function strongly_connected_components(graph::LinkedHashMap{T,LinkedHashSet{T}})::Vector{LinkedHashSet{T}} where {T}
    index = 0
    stack = T[]
    result = LinkedHashSet{T}[]

    # The order of these does not matter (dart uses unlinked HashMap and HashSet).
    indices = IdDict{T,Int}()
    low_links = IdDict{T,Int}()
    on_stack = IdDict{T,Nothing}()

    # Iterative Tarjan traversal matching recursive DFS visit & finish order exactly,
    # avoiding Julia call-stack overflow on large straight-line CFGs.
    call_vertices = T[]
    call_succs = Vector{T}[]
    call_pos = Int[]

    for (root, _) in graph
        haskey(indices, root) && continue
        indices[root] = index
        low_links[root] = index
        index += 1
        push!(stack, root)
        on_stack[root] = nothing
        push!(call_vertices, root)
        push!(call_succs, collect(T, graph[root]))
        push!(call_pos, 1)

        while !isempty(call_vertices)
            v = call_vertices[end]
            succs = call_succs[end]
            pos = call_pos[end]
            if pos <= length(succs)
                call_pos[end] = pos + 1
                successor = succs[pos]
                if !haskey(indices, successor)
                    indices[successor] = index
                    low_links[successor] = index
                    index += 1
                    push!(stack, successor)
                    on_stack[successor] = nothing
                    push!(call_vertices, successor)
                    push!(call_succs, collect(T, graph[successor]))
                    push!(call_pos, 1)
                elseif haskey(on_stack, successor)
                    low_links[v] = min(low_links[v], low_links[successor])
                end
            else
                pop!(call_vertices)
                pop!(call_succs)
                pop!(call_pos)
                if !isempty(call_vertices)
                    parent = call_vertices[end]
                    low_links[parent] = min(low_links[parent], low_links[v])
                end
                if low_links[v] == indices[v]
                    component = LinkedHashSet{T}()
                    while true
                        neighbor = pop!(stack)
                        delete!(on_stack, neighbor)
                        push!(component, neighbor)
                        neighbor === v && break
                    end
                    push!(result, component)
                end
            end
        end
    end

    # Tarjan's algorithm produces a reverse topological sort; reversed, a topological sort.
    reverse(result)
end
