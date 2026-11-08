import std/[os, strutils, terminal]

## Muted terminal styling for the nkit CLI, following the striptease
## reference: section labels in bold white, descriptions in grey, errors
## in red. Colors are disabled when NO_COLOR is set or TERM is dumb.

const
  ansiReset = "\e[0m"
  ansiBoldWhite = "\e[1;37m"
  ansiGrey = "\e[90m"
  ansiRed = "\e[31m"
  ansiGreen = "\e[32m"
  ansiCyan = "\e[36m"

proc useColor*(): bool =
  getEnv("NO_COLOR") == "" and getEnv("TERM") != "dumb"

proc paint*(s, code: string): string =
  if useColor():
    code & s & ansiReset
  else:
    s

proc label*(s: string): string =
  ## Bold-white section header.
  paint(s, ansiBoldWhite)

proc grey*(s: string): string =
  ## Muted description text.
  paint(s, ansiGrey)

proc display*(msg: string) =
  echo msg

proc displayInfo*(msg: string) =
  echo paint("Info: ", ansiCyan) & msg

proc displaySuccess*(msg: string) =
  echo paint("Success: ", ansiGreen) & msg

proc displayError*(msg: string, quitProcess = false, code = 1) =
  stderr.writeLine(paint("Error: ", ansiRed) & msg)
  if quitProcess:
    quit(code)

proc stdinIsTty*(): bool =
  ## True when running attached to an interactive terminal.
  try:
    isatty(stdin)
  except CatchableError:
    false

proc prompt*(question: string, default = ""): string =
  ## Asks `question` on a TTY and reads one line. Returns `default`
  ## on empty input, EOF, or when stdin is not interactive.
  if not stdinIsTty():
    return default
  if default.len > 0:
    stdout.write(question & " [" & default & "]: ")
  else:
    stdout.write(question & ": ")
  stdout.flushFile()
  try:
    let line = stdin.readLine().strip()
    if line.len == 0: default else: line
  except EOFError, IOError:
    default
