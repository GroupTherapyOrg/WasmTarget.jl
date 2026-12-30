module WasmTargetUnicodeExt

using Base.Experimental: @overlay
using Unicode
using WasmTarget

# Unicode.combining_class loads the second field of the property record utf8proc returns the address of. A module calls a function
# that reads it (dev/clib/unicode.c), since the record is in the library's memory.
@overlay WasmTarget.EXT_METHOD_TABLE function Unicode.combining_class(uc::Integer)
    return 0x000301 <= uc <= 0x10ffff ? ccall((:wt_combining_class, "julia_c"), Int32, (UInt32,), uc) % UInt16 : 0x0000
end

end # module
