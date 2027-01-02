# Keep the pinned text's ligatures, spaces and unknown glyphs. The text
# writer adds a blank line after each block and a form feed after each page.
set -euo pipefail
mutool draw -q -F txt -O preserve-ligatures,preserve-whitespace,clip,use-cid-for-unknown-unicode "$1" |
    sed '/^\f$/d; /^$/d'
