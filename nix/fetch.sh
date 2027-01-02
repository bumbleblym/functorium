# Keep the pinned bundle if a daemon or shell replaces the default trust
# path. Add readable local roots without changing the caller's files.
set -euo pipefail
roots=$(mktemp)
trap 'rm -f "$roots"' EXIT
cp "$FUNCTORIUM_CA" "$roots"
for path in "${NIX_SSL_CERT_FILE:-}" "${SSL_CERT_FILE:-}"; do
    if [[ -f "$path" && -r "$path" && -s "$path" ]]; then
        printf '\n' >> "$roots"
        cat "$path" >> "$roots"
    fi
done

request() {
    curl -q --fail --silent --show-error --location --max-time 35 \
        --cacert "$roots" --user-agent Functorium-source-review --globoff --proto =http,https "$@"
}

case "$1" in
    text) request -- "$2" ;;
    binary) request --output "$3" -- "$2" ;;
    metadata)
        url=$(request -- "$2" | xmllint --html --xpath \
            'string((//meta[@name="citation_pdf_url"]/@content)[last()])' - 2>/dev/null)
        [[ -n "$url" ]] || { echo 'No citation PDF' >&2; exit 1; }
        printf '%s' "$url" ;;
    *) echo "Unknown fetch mode: $1" >&2; exit 1 ;;
esac
