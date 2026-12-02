# Layout.jl - Shared page shell for WasmTarget.jl documentation.
#
# Cool drafting-slate compiler cousin of Therapy.jl with inline wasmtarget.svg,
# frosted sticky header (h-16 = 4rem), and MainEl pt-10 (2.5rem) locked to the
# sticky TOC offset (top: 6.5rem) so the right-hand TOC rail never drifts on scroll.

const _WT_NAV_ITEMS = [
    ("getting-started", "Guide"),
    ("architecture", "Architecture"),
    ("interop", "Interop"),
    ("support", "Support"),
    ("showcase", "Showcase"),
    ("api", "API"),
]

const _WASMTARGET_MARK = """<svg class="w-7 h-7 shrink-0" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" role="img" aria-hidden="true"><circle cx="50" cy="50" r="37" fill="#FBF8F1" stroke="#211C16" stroke-width="5"/><circle cx="50" cy="50" r="24" fill="#4063D8" stroke="#211C16" stroke-width="5"/><circle cx="50" cy="50" r="10.5" fill="#CB3C33" stroke="#211C16" stroke-width="4.5"/></svg>"""

const _WT_GITHUB_ICON = """<svg class="w-[18px] h-[18px]" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 0c-6.626 0-12 5.373-12 12 0 5.302 3.438 9.8 8.207 11.387.599.111.793-.261.793-.577v-2.234c-3.338.726-4.033-1.416-4.033-1.416-.546-1.387-1.333-1.756-1.333-1.756-1.089-.745.083-.729.083-.729 1.205.084 1.839 1.237 1.839 1.237 1.07 1.834 2.807 1.304 3.492.997.107-.775.418-1.305.762-1.604-2.665-.305-5.467-1.334-5.467-5.931 0-1.311.469-2.381 1.236-3.221-.124-.303-.535-1.524.117-3.176 0 0 1.008-.322 3.301 1.23.957-.266 1.983-.399 3.003-.404 1.02.005 2.047.138 3.006.404 2.291-1.552 3.297-1.23 3.297-1.23.653 1.653.242 2.874.118 3.176.77.84 1.235 1.911 1.235 3.221 0 4.609-2.807 5.624-5.479 5.921.43.372.823 1.102.823 2.222v3.293c0 .319.192.694.801.576 4.765-1.589 8.199-6.086 8.199-11.386 0-6.627-5.373-12-12-12z"/></svg>"""

"""Resolve a docs route path against the active `THERAPY_BASE` prefix."""
function docs_href(path::AbstractString = "/")
    base = rstrip(get(ENV, "THERAPY_BASE", "/WasmTarget.jl"), '/')
    clean = startswith(path, "/") ? path : "/$(path)"
    return isempty(base) ? clean : "$(base)$(clean)"
end

"""WasmTarget.jl wordmark paired with the real wasmtarget.svg mark."""
function WasmTargetWordmark()
    return NavLink(
        docs_href("/"),
        RawHtml(
            """$(_WASMTARGET_MARK)<span class="text-[1.0625rem] font-semibold tracking-[-0.025em] text-[var(--text)]">WasmTarget<span style="color:var(--jl-dot)">.</span><span style="color:var(--jl-j)">j</span><span style="color:var(--jl-l)">l</span></span>""",
        );
        class = "inline-flex items-center gap-2.5 no-underline hover:opacity-80 transition-opacity shrink-0",
        active_class = "",
    )
end

function Layout(content)
    return Div(
        :class => "min-h-screen flex flex-col overflow-x-clip transition-colors",
        Header(
            Symbol("data-transition-persist") => "docs-header",
            :class =>
                "sticky top-0 z-40 h-16 px-4 sm:px-8 backdrop-blur-md backdrop-saturate-150 border-b border-[var(--hairline)]",
            :style => "background:var(--header-bg)",
            Div(
                :class =>
                    "max-w-6xl mx-auto h-full flex items-center justify-between gap-4",
                WasmTargetWordmark(),
                Nav(
                    Symbol("aria-label") => "Primary navigation",
                    :class => "flex items-center gap-1",
                    Div(
                        :class => "hidden lg:flex items-center gap-1",
                        [
                            NavLink(
                                docs_href("/$(slug)/"),
                                label;
                                class = "wt-nav-link",
                                active_class = "wt-nav-link-on",
                                inactive_class = "",
                            )
                            for (slug, label) in _WT_NAV_ITEMS
                        ]...,
                    ),
                    Details(
                        Symbol("data-mobile-nav") => "",
                        :class => "relative lg:hidden",
                        Summary(
                            Symbol("aria-label") => "Open navigation menu",
                            :class => "wt-icon-btn",
                            RawHtml(
                                """<svg class="w-[18px] h-[18px]" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg>""",
                            ),
                        ),
                        Div(
                            :class =>
                                "wt-glass absolute right-0 top-full mt-2.5 w-52 p-1.5 flex flex-col gap-0.5",
                            [
                                NavLink(
                                    docs_href("/$(slug)/"),
                                    label;
                                    class = "wt-nav-link justify-start w-full",
                                    active_class = "wt-nav-link-on",
                                    inactive_class = "",
                                )
                                for (slug, label) in _WT_NAV_ITEMS
                            ]...,
                        ),
                    ),
                    A(
                        :href => "https://github.com/GroupTherapyOrg/WasmTarget.jl",
                        :target => "_blank",
                        Symbol("aria-label") => "WasmTarget.jl on GitHub",
                        :class => "wt-icon-btn ml-1",
                        RawHtml(_WT_GITHUB_ICON),
                    ),
                    Div(
                        Symbol("data-transition-persist") => "dark-mode-toggle",
                        :class => "contents",
                        DarkModeToggle(),
                    ),
                ),
            ),
        ),
        # Locked pt-10 (2.5rem) + sticky header h-16 (4rem) == 6.5rem sticky TOC top
        MainEl(
            :id => "page-content",
            :class => "flex-1 w-full max-w-6xl mx-auto px-4 sm:px-8 pt-10 pb-24",
            content,
        ),
        Footer(
            :class => "border-t border-[var(--hairline)] px-4 sm:px-8 py-8",
            Div(
                :class =>
                    "max-w-6xl mx-auto flex flex-wrap gap-x-6 gap-y-2 items-center justify-center sm:justify-between text-sm wt-muted",
                A(
                    :href => "https://github.com/GroupTherapyOrg",
                    :target => "_blank",
                    :class => "no-underline hover:text-[var(--text)] transition-colors",
                    "GroupTherapyOrg",
                ),
                Div(
                    :class => "flex flex-wrap items-center gap-5",
                    A(
                        :href => docs_href("/ecosystem/"),
                        :class => "no-underline hover:text-[var(--text)] transition-colors",
                        "Ecosystem",
                    ),
                    A(
                        :href => "https://github.com/GroupTherapyOrg/WasmTarget.jl",
                        :target => "_blank",
                        :class => "no-underline hover:text-[var(--text)] transition-colors",
                        "WasmTarget.jl",
                    ),
                    A(
                        :href => "https://github.com/GroupTherapyOrg/Therapy.jl",
                        :target => "_blank",
                        :class => "no-underline hover:text-[var(--text)] transition-colors",
                        "Therapy.jl",
                    ),
                    A(
                        :href => "https://github.com/GroupTherapyOrg/WasmMakie.jl",
                        :target => "_blank",
                        :class => "no-underline hover:text-[var(--text)] transition-colors",
                        "WasmMakie.jl",
                    ),
                    A(
                        :href => "https://github.com/GroupTherapyOrg/Snapshot.jl",
                        :target => "_blank",
                        :class => "no-underline hover:text-[var(--text)] transition-colors",
                        "Snapshot.jl",
                    ),
                ),
                P(
                    :class => "m-0",
                    "Built with ",
                    RawHtml(
                        """<span class="font-medium text-[var(--text)]">Therapy<span style="color:var(--jl-dot)">.</span><span style="color:var(--jl-j)">j</span><span style="color:var(--jl-l)">l</span></span>""",
                    ),
                    " + ",
                    RawHtml(
                        """<span class="font-medium text-[var(--text)]">WasmMakie<span style="color:var(--jl-dot)">.</span><span style="color:var(--jl-j)">j</span><span style="color:var(--jl-l)">l</span></span>""",
                    ),
                ),
            ),
        ),
        RawHtml(
            """<script>(function(){document.addEventListener('click',function(e){var menu=document.querySelector('[data-mobile-nav]');if(menu&&menu.open&&(!menu.contains(e.target)||e.target.closest('[data-mobile-nav] a')))menu.removeAttribute('open');});document.addEventListener('keydown',function(e){var menu=document.querySelector('[data-mobile-nav]');if(e.key==='Escape'&&menu&&menu.open){menu.removeAttribute('open');var s=menu.querySelector('summary');if(s)s.focus();}});})();</script>""",
        ),
    )
end
