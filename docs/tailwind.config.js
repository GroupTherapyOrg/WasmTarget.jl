/** @type {import('tailwindcss').Config} */
module.exports = {
    content: [
        "./src/**/*.jl"
    ],
    darkMode: 'class',
    theme: {
        extend: {
            fontFamily: {
                sans: [
                    'Inter',
                    '-apple-system',
                    'BlinkMacSystemFont',
                    'SF Pro Display',
                    'SF Pro Text',
                    'Helvetica Neue',
                    'Segoe UI',
                    'Roboto',
                    'sans-serif'
                ],
                mono: [
                    'JuliaMono',
                    'SF Mono',
                    'ui-monospace',
                    'Fira Code',
                    'Menlo',
                    'Consolas',
                    'monospace'
                ]
            }
        }
    },
    plugins: [],
}
