#!/bin/sh

# List of files
FILES="
about.html
compress-pdf-for-email.html
compress-pdf-to-100kb.html
compress-pdf-to-1mb.html
compress-pdf-to-200kb.html
compress-pdf-to-2mb.html
compress-pdf-to-500kb.html
faq.html
hyper-compress.html
kura.html
licensing.html
pdf-converter.html
pdf-editor.html
pdf-merge-split.html
pdf-security.html
pdf-security.html
privacy.html
404.html
terms.html
wasm-settings.html
"

CONTAINER="bentopdf"

for FILE in $FILES; do
    docker exec "$CONTAINER" sh -c '
        find / -type f -name "$1" \
            -exec sh -c '\''echo "<html><head><meta http-equiv=\"refresh\" content=\"0;url=/\"></head></html>" > "$1"'\'' _ {} \; 2>/dev/null
    ' _ "$FILE"
done
