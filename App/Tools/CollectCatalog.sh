set -eu
for architecture in $ARCHS; do
  directory="$SCRIPT_INPUT_FILE_2/$architecture"
  sources="$directory/Kado.SwiftFileList"
  if [ -f "$sources" ]; then
    break
  fi
done
test -s "$sources"
{
  printf '{"catalog":'
  cat "$SCRIPT_INPUT_FILE_1"
  printf ',"extractions":['
  separator=''
  while IFS= read -r source || [ -n "$source" ]; do
    filename=${source##*/}
    data="$directory/${filename%.swift}.stringsdata"
    test -s "$data"
    printf '%s' "$separator"
    cat "$data"
    separator=','
  done < "$sources"
  printf ']}\n'
} > "$SCRIPT_OUTPUT_FILE_0"
