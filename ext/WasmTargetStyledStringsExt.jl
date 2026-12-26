module WasmTargetStyledStringsExt

using Base.Experimental: @overlay
using StyledStrings
using WasmTarget

# StyledStrings reads the user's own faces from a file of the depot before the first styled text. A module has no
# files, so its faces are those the package and the program define, and the colors the program's ENV names.
@overlay WasmTarget.EXT_METHOD_TABLE function StyledStrings.load_customisations!(; force::Bool = false)
    !force && StyledStrings.HAVE_LOADED_CUSTOMISATIONS[] && return nothing
    StyledStrings.Legacy.load_env_colors!()
    StyledStrings.HAVE_LOADED_CUSTOMISATIONS[] = true
    return nothing
end

end
