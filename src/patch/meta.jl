# Meta.parse by overlay: Julia's parser is JuliaSyntax, written in Julia and part of Base, which Core._parse holds behind a call of the
# world it was made in (JuliaSyntax's hooks.jl core_parser_hook). A module holds the parser itself and calls it. Left out of the
# hook are its debugging log and its last resort, the older parser written in Scheme, for a defect of its own: here such a defect
# is the error it is.
@static if VERSION < v"1.13-"

@quarantine pin"julia/base/meta.jl:195 _parse_string" "Julia's parser reached through Core._parse, a global the runtime sets; a module calls it by its name" Base.JuliaSyntax.parse! function _parse_text(code::String, filename::String, lineno::Int, offset::Int, options::Symbol)::Tuple{Any,Int}
    local stream = Base.JuliaSyntax.ParseStream(code, offset + 1)
    if options === :statement || options === :atom
        Base.JuliaSyntax.bump_trivia(stream)
        Base.JuliaSyntax.peek(stream) == Base.JuliaSyntax.K"EndMarker" && return (nothing, Int(Base.JuliaSyntax.last_byte(stream)))
    end
    Base.JuliaSyntax.parse!(stream; rule = options)
    if options === :statement
        Base.JuliaSyntax.bump_trivia(stream; skip_newlines = false)
        Base.JuliaSyntax.peek(stream) == Base.JuliaSyntax.K"NewlineWs" && Base.JuliaSyntax.bump(stream)
    end
    local ex::Any = Base.JuliaSyntax.any_error(stream) ? _parse_failure(stream, filename, lineno, options) :
        Base.JuliaSyntax.build_tree(Expr, stream; filename = filename, first_line = lineno)
    return (ex, Int(Base.JuliaSyntax.last_byte(stream)))
end
# the expression for a text that is no program: an error, or that it is unfinished, its message drawn under the text
@quarantine pin"julia/base/meta.jl:195 _parse_string" "what Julia's parser returns for a text with a mistake in it" Base.JuliaSyntax.ParseError function _parse_failure(stream::Base.JuliaSyntax.ParseStream, filename::String, lineno::Int, options::Symbol)::Expr
    local pos = Base.JuliaSyntax.last_non_whitespace_byte(stream)
    local tree = Base.JuliaSyntax.build_tree(Base.JuliaSyntax.SyntaxNode, stream; first_line = lineno, filename = filename)
    local tag = Base.JuliaSyntax._incomplete_tag(tree, pos)
    local exc = Base.JuliaSyntax.ParseError(stream; filename = filename, first_line = lineno, incomplete_tag = tag)
    local failure = Expr(tag === :none ? :error : :incomplete, Base.Meta.ParseError(sprint(showerror, exc), exc))
    options === :all || return failure
    local top = Expr(tree)
    local i = findfirst(Base.JuliaSyntax._has_nested_error, top.args)::Int
    i > 1 && top.args[i-1] isa LineNumberNode && (i -= 1)
    resize!(top.args, i - 1)
    local (_, at) = Base.JuliaSyntax._first_error(tree)
    push!(top.args, LineNumberNode(Base.JuliaSyntax.source_line(at), filename))
    push!(top.args, failure)
    return top
end
@quarantine pin"julia/base/meta.jl:195 _parse_string" "Base calls the parser through Core._parse, a global the runtime sets; a module calls it by its name" Base.Meta._parse_string @overlay METHOD_TABLE function Base.Meta._parse_string(text::AbstractString, filename::AbstractString, lineno::Integer, index::Integer, options)::Tuple{Any,Int}
    1 <= index <= ncodeunits(text) + 1 || throw(BoundsError(text, index))
    local (ex, offset) = _parse_text(String(text), String(filename), Int(lineno), Int(index) - 1, options)
    return (ex, offset + 1)
end

# The two functions of JuliaSyntax's expr.jl that make an Expr of a node's children, as they stand there but for one thing: an operator
# with a dot (`.+`) is held for its parent as its head and its name, which JuliaSyntax puts in a tuple. A tuple of a value of any type
# is of a type for each, and one put among the values it may itself hold is of types without end; here it is an Expr of a head no text has
@quarantine pin"julia/base/meta.jl:195 _parse_string" "JuliaSyntax's expr.jl _fixup_Expr_children!, an Expr of a dotted name read where its own reads a tuple" Base.JuliaSyntax._fixup_Expr_children! @overlay METHOD_TABLE function Base.JuliaSyntax._fixup_Expr_children!(head::Base.JuliaSyntax.SyntaxHead, loc::LineNumberNode, args::Vector{Any})::Vector{Any}
    k = Base.JuliaSyntax.kind(head)
    eq_to_kw_in_call = ((k == Base.JuliaSyntax.K"call" || k == Base.JuliaSyntax.K"dotcall") &&
                        Base.JuliaSyntax.is_prefix_call(head)) || k == Base.JuliaSyntax.K"ref"
    eq_to_kw_in_params = k != Base.JuliaSyntax.K"vect"   && k != Base.JuliaSyntax.K"curly" &&
                         k != Base.JuliaSyntax.K"braces" && k != Base.JuliaSyntax.K"ref"
    coalesce_dot = k in Base.JuliaSyntax.KSet"call dotcall curly" ||
                   (k == Base.JuliaSyntax.K"quote" && Base.JuliaSyntax.flags(head) == Base.JuliaSyntax.COLON_QUOTE)
    for i in 1:length(args)
        arg = args[i]
        was_parens = Base.JuliaSyntax.@isexpr(arg, :parens)
        arg = Base.JuliaSyntax._strip_parens(arg)
        if Base.JuliaSyntax.@isexpr(arg, :(=)) && eq_to_kw_in_call && i > 1
            arg = Expr(:kw, arg.args...)
        elseif k != Base.JuliaSyntax.K"parens" && Base.JuliaSyntax.@isexpr(arg, :., 1) && Base.Meta.isexpr(arg.args[1], :dotted_name, 2)
            h, a = (arg.args[1]::Expr).args
            h = h::Base.JuliaSyntax.SyntaxHead
            arg = ((!was_parens && coalesce_dot && i == 1) ||
                   (k == Base.JuliaSyntax.K"comparison" && iseven(i)) ||
                   Base.JuliaSyntax.is_syntactic_operator(h)) ?
                Symbol(".", a) : Expr(:., a)
        elseif Base.JuliaSyntax.@isexpr(arg, :parameters) && eq_to_kw_in_params
            pargs = arg.args
            for j = 1:length(pargs)
                pj = pargs[j]
                if Base.JuliaSyntax.@isexpr(pj, :(=))
                    pargs[j] = Expr(:kw, pj.args...)
                end
            end
        elseif k == Base.JuliaSyntax.K"let" && i == 1 && Base.JuliaSyntax.@isexpr(arg, :block)
            filter!(a -> !(a isa LineNumberNode), arg.args)
        end
        args[i] = arg
    end
    return args
end
@quarantine pin"julia/base/meta.jl:195 _parse_string" "JuliaSyntax's expr.jl _internal_node_to_Expr, an Expr of a dotted name made where its own makes a tuple" Base.JuliaSyntax._internal_node_to_Expr @overlay METHOD_TABLE function Base.JuliaSyntax._internal_node_to_Expr(source::Base.JuliaSyntax.SourceFile, srcrange::UnitRange{Int}, head::Base.JuliaSyntax.SyntaxHead, childranges::Vector{UnitRange{Int}}, childheads::Vector{Base.JuliaSyntax.SyntaxHead}, args::Vector{Any})::Any
    k = Base.JuliaSyntax.kind(head)
    if (k == Base.JuliaSyntax.K"var" || k == Base.JuliaSyntax.K"char") && length(args) == 1
        # Ideally we'd like `@check length(args) == 1` as an invariant for all
        # K"var" and K"char" nodes, but this discounts having embedded error
        # nodes when ignore_errors=true is set.
        return args[1]
    elseif k == Base.JuliaSyntax.K"string"
        return Base.JuliaSyntax._string_to_Expr(args)
    end

    loc = Base.JuliaSyntax.source_location(LineNumberNode, source, first(srcrange))
    endloc = Base.JuliaSyntax.source_location(LineNumberNode, source, last(srcrange))

    if k == Base.JuliaSyntax.K"cmdstring"
        return Expr(:macrocall, GlobalRef(Core, Symbol("@cmd")), loc, Base.JuliaSyntax._string_to_Expr(args))
    end

    Base.JuliaSyntax._fixup_Expr_children!(head, loc, args)

    headstr = Base.JuliaSyntax.untokenize(head, include_flag_suff=false)
    headsym = !isnothing(headstr) ?
              Symbol(headstr) :
              error("Can't untokenize head of kind $(k)")

    if k == Base.JuliaSyntax.K"?"
        headsym = :if
    elseif k == Base.JuliaSyntax.K"op=" && length(args) == 3
        lhs = args[1]
        op = args[2]
        rhs = args[3]
        headstr = string(args[2], '=')
        if Base.JuliaSyntax.is_dotted(head)
            headstr = '.'*headstr
        end
        headsym = Symbol(headstr)
        args = Any[lhs, rhs]
    elseif k == Base.JuliaSyntax.K"macrocall"
        if length(args) >= 2
            a2 = args[2]
            if Base.JuliaSyntax.@isexpr(a2, :macrocall) && Base.JuliaSyntax.kind(childheads[1]) == Base.JuliaSyntax.K"CmdMacroName"
                # Fix up for custom cmd macros like foo`x`
                args[2] = a2.args[3]
            end
        end
        do_lambda = Base.JuliaSyntax._extract_do_lambda!(args)
        Base.JuliaSyntax._reorder_parameters!(args, 2)
        insert!(args, 2, loc)
        if do_lambda isa Expr
            return Expr(:do, Expr(headsym, args...), do_lambda)
        end
    elseif k == Base.JuliaSyntax.K"block" || (k == Base.JuliaSyntax.K"toplevel" && !Base.JuliaSyntax.has_flags(head, Base.JuliaSyntax.TOPLEVEL_SEMICOLONS_FLAG))
        if isempty(args)
            push!(args, loc)
        else
            resize!(args, 2*length(args))
            for i = length(childranges):-1:1
                args[2*i] = args[i]
                args[2*i-1] = Base.JuliaSyntax.source_location(LineNumberNode, source, first(childranges[i]))
            end
        end
        if k == Base.JuliaSyntax.K"block" && Base.JuliaSyntax.has_flags(head, Base.JuliaSyntax.PARENS_FLAG)
            popfirst!(args)
        end
    elseif k == Base.JuliaSyntax.K"doc"
        headsym = :macrocall
        args = Any[GlobalRef(Core, Symbol("@doc")), loc, args...]
    elseif k == Base.JuliaSyntax.K"dotcall" || k == Base.JuliaSyntax.K"call"
        # Julia's standard `Expr` ASTs have children stored in a canonical
        # order which is often not always source order. We permute the children
        # here as necessary to get the canonical order.
        if Base.JuliaSyntax.is_infix_op_call(head) || Base.JuliaSyntax.is_postfix_op_call(head)
            args[2], args[1] = args[1], args[2]
        end
        # Lower (call x ') to special ' head
        if Base.JuliaSyntax.is_postfix_op_call(head) && args[1] == Symbol("'")
            popfirst!(args)
            headsym = Symbol("'")
        end
        do_lambda = Base.JuliaSyntax._extract_do_lambda!(args)
        # Move parameters blocks to args[2]
        Base.JuliaSyntax._reorder_parameters!(args, 2)
        if headsym === :dotcall
            funcname = args[1]
            if Base.JuliaSyntax.is_prefix_call(head)
                headsym = :.
                args = Any[funcname, Expr(:tuple, args[2:end]...)]
            else
                # operator calls
                headsym = :call
                if funcname isa Symbol
                    args[1] = Symbol(:., funcname)
                end # else funcname could be an Expr(:error), just propagate it
            end
        end
        if do_lambda isa Expr
            return Expr(:do, Expr(headsym, args...), do_lambda)
        end
    elseif k == Base.JuliaSyntax.K"."
        if length(args) == 2
            a2 = args[2]
            if !Base.JuliaSyntax.@isexpr(a2, :quote) && !(a2 isa QuoteNode)
                args[2] = QuoteNode(a2)
            end
        elseif length(args) == 1
            # Hack: Here we preserve the head of the operator to determine whether
            # we need to coalesce it with the dot into a single symbol later on.
            args[1] = Expr(:dotted_name, childheads[1], args[1])
        end
    elseif k == Base.JuliaSyntax.K"ref" || k == Base.JuliaSyntax.K"curly"
        # Move parameters blocks to args[2]
        Base.JuliaSyntax._reorder_parameters!(args, 2)
    elseif k == Base.JuliaSyntax.K"for"
        iters = Base.JuliaSyntax._append_iterspec!(Any[], args[1])
        args[1] = length(iters) == 1 ? Base.JuliaSyntax.only(iters) : Expr(:block, iters...)
        # Add extra line number node for the `end` of the block. This may seem
        # useless but it affects code coverage.
        push!(args[2].args, endloc)
    elseif k == Base.JuliaSyntax.K"while"
        # Line number node for the `end` of the block as in `for` loops.
        push!(args[2].args, endloc)
    elseif k in Base.JuliaSyntax.KSet"tuple vect braces"
        # Move parameters blocks to args[1]
        Base.JuliaSyntax._reorder_parameters!(args, 1)
    elseif k == Base.JuliaSyntax.K"where"
        if length(args) == 2
            a2 = args[2]
            if Base.JuliaSyntax.@isexpr(a2, :braces)
                a2a = a2.args
                Base.JuliaSyntax._reorder_parameters!(a2a, 2)
                args = Any[args[1], a2a...]
            end
        end
    elseif k == Base.JuliaSyntax.K"catch"
        if Base.JuliaSyntax.kind(childheads[1]) == Base.JuliaSyntax.K"Placeholder"
            args[1] = false
        end
    elseif k == Base.JuliaSyntax.K"try"
        # Try children in source order:
        #   try_block catch_var catch_block else_block finally_block
        # Expr ordering:
        #   try_block catch_var catch_block [finally_block] [else_block]
        try_ = args[1]
        catch_var = false
        catch_ = false
        else_ = false
        finally_ = false
        for i in 2:length(args)
            a = args[i]
            if Base.JuliaSyntax.@isexpr(a, :catch)
                catch_var = a.args[1]
                catch_ = a.args[2]
            elseif Base.JuliaSyntax.@isexpr(a, :else)
                else_ = Base.JuliaSyntax.only(a.args)
            elseif Base.JuliaSyntax.@isexpr(a, :finally)
                finally_ = Base.JuliaSyntax.only(a.args)
            elseif Base.JuliaSyntax.@isexpr(a, :error)
                finally_ = Expr(:block, a) # Unclear where to put this but here will do?
            else
                throw(AssertionError("Illegal subclause in `try`"))
            end
        end
        args = Any[try_, catch_var, catch_]
        if finally_ !== false || else_ !== false
            push!(args, finally_)
            if else_ !== false
                push!(args, else_)
            end
        end
    elseif k == Base.JuliaSyntax.K"generator"
        # Reconstruct the nested Expr form for generator from our flatter
        # source-ordered `generator` format.
        gen = args[1]
        for j = length(args):-1:2
            gen = Expr(:generator, gen)
            Base.JuliaSyntax._append_iterspec!(gen.args, args[j])
            if j < length(args)
                # Additional `for`s flatten the inner generator
                gen = Expr(:flatten, gen)
            end
        end
        return gen
    elseif k == Base.JuliaSyntax.K"filter"
        @assert length(args) == 2
        args = Base.JuliaSyntax._append_iterspec!(Any[args[2]], args[1])
    elseif k == Base.JuliaSyntax.K"nrow" || k == Base.JuliaSyntax.K"ncat"
        # For lack of a better place, the dimension argument to nrow/ncat
        # is stored in the flags
        pushfirst!(args, Base.JuliaSyntax.numeric_flags(Base.JuliaSyntax.flags(head)))
    elseif k == Base.JuliaSyntax.K"typed_ncat"
        insert!(args, 2, Base.JuliaSyntax.numeric_flags(Base.JuliaSyntax.flags(head)))
    elseif k == Base.JuliaSyntax.K"elseif"
        # Block for conditional's source location
        args[1] = Expr(:block, loc, args[1])
    elseif k == Base.JuliaSyntax.K"->"
        a1 = args[1]
        if Base.JuliaSyntax.@isexpr(a1, :tuple)
            # TODO: This makes the Expr form objectively worse for the sake of
            # compatibility. We should consider deleting this special case in
            # the future as a minor change.
            if length(a1.args) == 1 &&
                    (!Base.JuliaSyntax.has_flags(childheads[1], Base.JuliaSyntax.PARENS_FLAG) ||
                     !Base.JuliaSyntax.has_flags(childheads[1], Base.JuliaSyntax.TRAILING_COMMA_FLAG)) &&
                    !Meta.isexpr(a1.args[1], :parameters)
                # `(a) -> c` is parsed without tuple on lhs in Expr form
                args[1] = a1.args[1]
            elseif length(a1.args) == 2 && (a11 = a1.args[1]; Base.JuliaSyntax.@isexpr(a11, :parameters) &&
                                            length(a11.args) <= 1 && !Meta.isexpr(a1.args[2], :(...)))
                # `(a; b=1) -> c`  parses args as `block` in Expr form :-(
                if length(a11.args) == 0
                    args[1] = Expr(:block, a1.args[2])
                else
                    a111 = Base.JuliaSyntax.only(a11.args)
                    assgn = Base.JuliaSyntax.@isexpr(a111, :kw) ? Expr(:(=), a111.args...) : a111
                    argloc = Base.JuliaSyntax.source_location(LineNumberNode, source, last(childranges[1]))
                    args[1] = Expr(:block, a1.args[2], argloc, assgn)
                end
            end
        end
        a2 = args[2]
        # Add function source location to rhs; add block if necessary
        if Base.JuliaSyntax.@isexpr(a2, :block)
            pushfirst!(a2.args, loc)
        else
            args[2] = Expr(:block, loc, args[2])
        end
    elseif k == Base.JuliaSyntax.K"function"
        if length(args) > 1
            if Base.JuliaSyntax.has_flags(head, Base.JuliaSyntax.SHORT_FORM_FUNCTION_FLAG)
                a1 = args[1]
                a2 = args[2]
                if !Base.JuliaSyntax.@isexpr(a2, :block) && !Base.JuliaSyntax.@isexpr(a1, Symbol("'"))
                    args[2] = Expr(:block, a2)
                end
                headsym = :(=)
            else
                a1 = args[1]
                if Base.JuliaSyntax.@isexpr(a1, :tuple)
                    # Convert to weird Expr forms for long-form anonymous functions.
                    #
                    # (function (tuple (... xs)) body) ==> (function (... xs) body)
                    if length(a1.args) == 1 && (a11 = a1.args[1]; Base.JuliaSyntax.@isexpr(a11, :...))
                        # function (xs...) \n body end
                        args[1] = a11
                    end
                end
            end
            arg2 = args[2]
            # Add location if not ErrorVal or unwrapped block
            Base.JuliaSyntax.@isexpr(arg2, :block) && pushfirst!(arg2.args, loc)
        end
    elseif k == Base.JuliaSyntax.K"macro"
        if length(args) > 1
            pushfirst!((args[2]::Expr).args, loc)
        end
    elseif k == Base.JuliaSyntax.K"module"
        pushfirst!(args, !Base.JuliaSyntax.has_flags(head, Base.JuliaSyntax.BARE_MODULE_FLAG))
        pushfirst!((args[3]::Expr).args, loc)
    elseif k == Base.JuliaSyntax.K"inert"
        return QuoteNode(Base.JuliaSyntax.only(args))
    elseif k == Base.JuliaSyntax.K"quote" && length(args) == 1
        a1 = Base.JuliaSyntax.only(args)
        if !(a1 isa Expr || a1 isa QuoteNode || a1 isa Bool)
            # Flisp parser does an optimization here: simple values are stored
            # as inert QuoteNode rather than in `Expr(:quote)` quasiquote
            return QuoteNode(a1)
        end
    elseif k == Base.JuliaSyntax.K"do"
        # Temporary head which is picked up by _extract_do_lambda
        headsym = :do_lambda
    elseif k == Base.JuliaSyntax.K"let"
        a1 = args[1]
        if Base.JuliaSyntax.@isexpr(a1, :block)
            a1a = (args[1]::Expr).args
            # Ugly logic to strip the Expr(:block) in certain cases for compatibility
            if length(a1a) == 1
                a = a1a[1]
                if a isa Symbol || Base.JuliaSyntax.@isexpr(a, :(=)) || Base.JuliaSyntax.@isexpr(a, :(::))
                    args[1] = a
                end
            end
        end
    elseif k == Base.JuliaSyntax.K"local" || k === Base.JuliaSyntax.K"global"
        if length(args) == 1
            a1 = args[1]
            if Base.JuliaSyntax.@isexpr(a1, :const)
                # Normalize `local const` to `const local`
                args[1] = Expr(headsym, (a1::Expr).args...)
                headsym = :const
            elseif Base.JuliaSyntax.@isexpr(a1, :tuple)
                # Normalize `global (x, y)` to `global x, y`
                args = a1.args
            end
        end
    elseif k == Base.JuliaSyntax.K"return" && isempty(args)
        push!(args, nothing)
    elseif k == Base.JuliaSyntax.K"juxtapose"
        headsym = :call
        pushfirst!(args, :*)
    elseif k == Base.JuliaSyntax.K"struct"
        @assert args[2].head == :block
        orig_fields = args[2].args
        fields = Expr(:block)
        for field in orig_fields
            if Base.JuliaSyntax.@isexpr(field, :macrocall) && field.args[1] == GlobalRef(Core, Symbol("@doc"))
                # @doc macro calls don't occur within structs, in Expr form.
                push!(fields.args, field.args[3])
                push!(fields.args, field.args[4])
            else
                push!(fields.args, field)
            end
        end
        args[2] = fields
        pushfirst!(args, Base.JuliaSyntax.has_flags(head, Base.JuliaSyntax.MUTABLE_FLAG))
    elseif k == Base.JuliaSyntax.K"importpath"
        headsym = :.
        for i = 1:length(args)
            ai = args[i]
            if ai isa QuoteNode
                # Permit nonsense additional quoting such as
                # import A.(:b).:c
                args[i] = ai.value
            end
        end
    elseif k == Base.JuliaSyntax.K"wrapper"
        # This should only happen for errors wrapped next to what should have
        # been single statements or atoms - represent these as blocks.
        headsym = :block
    end

    return Expr(headsym, args...)
end

elseif VERSION >= v"1.14-"

# Julia 1.14's parser makes a syntax tree (Base.Syntax), which Meta.parse turns into an Expr (JuliaSyntax's hooks.jl new_core_parser_hook)
@quarantine pin"julia/base/meta.jl:195 _parse_string" "Julia's parser reached through Core._parse, a global the runtime sets; a module calls it by its name" Base.JuliaSyntax.parse! function _parse_text(code::String, filename::String, lineno::Int, offset::Int, options::Symbol, edition::Tuple{Int,Int})::Tuple{Union{Nothing,Base.Syntax},Int}
    local stream = Base.JuliaSyntax.ParseStream(code, offset + 1; version = VersionNumber(edition))
    if options === :statement || options === :atom
        Base.JuliaSyntax.bump_trivia(stream)
        Base.JuliaSyntax.peek(stream) == Base.JuliaSyntax.K"EndMarker" && return (nothing, Int(Base.JuliaSyntax.last_byte(stream)))
    end
    Base.JuliaSyntax.parse!(stream; rule = options)
    if options === :statement
        Base.JuliaSyntax.bump_trivia(stream; skip_newlines = false)
        Base.JuliaSyntax.peek(stream) == Base.JuliaSyntax.K"NewlineWs" && Base.JuliaSyntax.bump(stream)
    end
    local tree = Base.JuliaSyntax.build_tree(Base.Syntax, stream; filename = filename, first_line = lineno)::Base.Syntax
    Base.JuliaSyntax.any_error(stream) && (tree = _parse_failure(stream, tree, filename, lineno, options))
    return (tree, Int(Base.JuliaSyntax.last_byte(stream)))
end
# the tree for a text that is no program: an error, or that it is unfinished, its message drawn under the text
@quarantine pin"julia/base/meta.jl:195 _parse_string" "what Julia's parser returns for a text with a mistake in it" Base.JuliaSyntax.ParseError function _parse_failure(stream::Base.JuliaSyntax.ParseStream, tree::Base.Syntax, filename::String, lineno::Int, options::Symbol)::Base.Syntax
    local pos = Base.JuliaSyntax.last_non_whitespace_byte(stream)
    local tag = Base.JuliaSyntax._incomplete_tag(Base.JuliaSyntax.first_tree_error(stream), pos)
    local exc = Base.JuliaSyntax.ParseError(stream; filename = filename, first_line = lineno, incomplete_tag = tag)
    local failure = Base.Meta.ParseError(sprint(showerror, exc), exc)
    options === :all || return Base.JuliaSyntax._make_error_ex(tree, tag, failure)
    # what stands before the first statement with an error, then the error
    local before = Base.Syntax[]
    for c in Base.children(tree)
        local err = Base.JuliaSyntax._nested_error(c)
        err === nothing || (push!(before, Base.JuliaSyntax._make_error_ex(err, tag, failure)); break)
        push!(before, c)
    end
    return Base.Syntax(tree.head, before, tree.value, tree, tree.context, tree.jl_source, tree.meta, tree.mod, tree.syntax_flags)
end
@quarantine pin"julia/base/meta.jl:195 _parse_string" "Base calls the parser through Core._parse, a global the runtime sets; a module calls it by its name" Base.Meta._parse_string @overlay METHOD_TABLE function Base.Meta._parse_string(text::AbstractString, filename::AbstractString, lineno::Integer, index::Integer, options, type, _parse::Base.VersionedParse)::Tuple{Any,Int}
    1 <= index <= ncodeunits(text) + 1 || throw(BoundsError(text, index))
    local (tree, offset) = _parse_text(String(text), String(filename), Int(lineno), Int(index) - 1, options, _parse.edition)
    return (type == Expr && tree !== nothing ? Base.syntax_to_expr(tree) : tree, offset + 1)
end

end

@static if VERSION < v"1.13-" || VERSION >= v"1.14-"
# JuliaSyntax has a copy of Base's own normalizing of names, with a function of C's for utf8proc to call: the same two steps here as in
# Base's (src/patch/unicode.jl utf8proc_decompose)
@quarantine pin"julia/base/strings/unicode.jl:160 utf8proc_decompose" "JuliaSyntax hands utf8proc a C function pointer that maps each code point; a wasm module's library takes none, so the text is mapped and then decomposed" Base.JuliaSyntax.utf8proc_decompose @consistent_overlay METHOD_TABLE function Base.JuliaSyntax.utf8proc_decompose(str, options, buffer, nwords)::Int
    local text = isvalid(str) ? map(c -> Char(Base.JuliaSyntax.utf8proc_custom_func(UInt32(c), C_NULL)), String(str)) : String(str)
    local ret = ccall(:utf8proc_decompose, Int, (Ptr{UInt8}, Int, Ptr{UInt8}, Int, Cint), text, sizeof(text), buffer, nwords, options)
    ret < 0 && Base.Unicode.utf8proc_error(ret)
    return ret
end

# a floating point literal: its text without the underscores, a minus sign of Unicode's as C's, and the f of a Float32 as an e, given to
# strtod (src/patch/strtod.jl), whose ERANGE says whether it overflowed or underflowed
@quarantine pin"julia/src/support/strtod.c:101 jl_strtod_c" "a byte of the text a literal is in" Core.UInt8 literal_byte(s::Union{String,SubString}, i::Int)::UInt8 = codeunit(s, i)
@quarantine pin"julia/src/support/strtod.c:101 jl_strtod_c" "a byte of the text a literal is in" Core.UInt8 literal_byte(s::Vector{UInt8}, i::Int)::UInt8 = s[i]
@quarantine pin"julia/src/support/strtod.c:101 jl_strtod_c" "the bits strtod reads from a literal, and whether C's errno would be ERANGE" Base.IOBuffer function literal_bits(str::Union{String,SubString,Vector{UInt8}}, i::Int, stop::Int, f::UInt8, sem::APFloatSemantics)::Tuple{UInt64,Bool}
    local out = Base.IOBuffer()
    while i < stop
        local b = literal_byte(str, i)
        if b == 0xe2 && i + 2 < stop && literal_byte(str, i + 1) == 0x88 && literal_byte(str, i + 2) == 0x92
            write(out, UInt8('-'))
            i += 3
            continue
        end
        b == UInt8('_') || write(out, b == f ? UInt8('e') : b)
        i += 1
    end
    local s = String(take!(out))
    local (bits, last, erange) = jl_strtod_c(s, 0, ncodeunits(s), sem)
    last == ncodeunits(s) || error("a floating point literal that strtod does not read whole")
    return (bits, erange)
end
@quarantine pin"julia/src/support/strtod.c:101 jl_strtod_c" "the parser reads a literal by the C library's strtod and its errno; a module reads it by the port of Julia's" Base.JuliaSyntax.parse_float_literal @overlay METHOD_TABLE function Base.JuliaSyntax.parse_float_literal(::Type{Float64}, str::Union{String,SubString,Vector{UInt8}}, firstind::Integer, endind::Integer)::Tuple{Float64,Symbol}
    local (bits, erange) = literal_bits(str, Int(firstind), Int(endind), UInt8('_'), APFLOAT_SEM_IEEEDOUBLE)
    local x = reinterpret(Float64, bits)
    return (x, erange ? (abs(x) < 1 ? :underflow : :overflow) : :ok)
end
@quarantine pin"julia/src/support/strtod.c:101 jl_strtod_c" "the parser reads a literal by the C library's strtof and its errno; a module reads it by the port of Julia's" Base.JuliaSyntax.parse_float_literal @overlay METHOD_TABLE function Base.JuliaSyntax.parse_float_literal(::Type{Float32}, str::Union{String,SubString,Vector{UInt8}}, firstind::Integer, endind::Integer)::Tuple{Float32,Symbol}
    local (bits, erange) = literal_bits(str, Int(firstind), Int(endind), UInt8('f'), APFLOAT_SEM_IEEESINGLE)
    local x = reinterpret(Float32, bits % UInt32)
    return (x, erange ? (abs(x) < 1 ? :underflow : :overflow) : :ok)
end

end
