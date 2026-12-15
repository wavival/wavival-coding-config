# Splits .tool_input.command into shell tokens, one per line:
#   ";"          command separator (; & | ( ) ` and newline)
#   "\u001fR<op>" redirection (2>&1, >file, <<EOF...)
#   other        word, with quotes and escapes already removed
def redir: "[0-9]*(?:&>>?|>>?|<<<|<<-?|<>|<)&?[0-9-]*";
def word: "(?:'[^']*'|\"(?:\\\\.|[^\"\\\\])*\"|\\\\.|[^\\s;&|()<>`'\"\\\\])+";
def sep: "[;&|()`\\n]";

(.tool_input.command // "")
| gsub("\\\\\n"; " ")
| [scan(redir + "|" + word + "|" + sep)]
| .[]
| if test("^" + sep + "$") then ";"
  elif test("^(?:" + redir + ")$") then "\u001fR" + .
  else
    gsub("'(?<s>[^']*)'|\"(?<d>(?:\\\\.|[^\"\\\\])*)\"|\\\\(?<e>.)";
      if .s != null then .s
      elif .d != null then (.d | gsub("\\\\(?<c>[\"\\\\$`])"; .c))
      else .e end)
    | gsub("\n"; " ")
  end
