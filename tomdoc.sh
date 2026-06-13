#!/bin/sh
#/ Usage: tomdoc.sh [options] [--] [<shell-script>...]
#/
#/     -h, --help               show help text
#/     --version                show version
#/     -t, --text               produce plain text (default format)
#/     -m, --markdown           produce markdown
#/     -g, --github-links       Check if shell script exists in a GitHub repo.
#/                              If it does, add markdown hyperlink to function name headings
#/                              with URL to function declaration line number in shell script
#/                              on GitHub (markdown mode only, requires Git installation).
#/     -a, --access <level>     filter by access level
#/
#/ Parse TomDoc'd shell scripts and generate pretty documentation from it.
#
# Written by Mathias Lafeldt <mathias.lafeldt@gmail.com>, later project was
# transfered to Tyler Akins <fidian@rumkin.com>.

set -e
test -n "$TOMDOCSH_DEBUG" && set -x

# Current version of tomdoc.sh.
TOMDOCSH_VERSION="0.1.10"

generate=generate_text
github_links=false
access=

while test "$#" -ne 0; do
    case "$1" in
    -h | --h | --he | --hel | --help)
        grep '^#/' <"$0" | cut -c4-
        exit 0
        ;;
    --version)
        printf "tomdoc.sh version %s\n" "$TOMDOCSH_VERSION"
        exit 0
        ;;
    -t | --t | --te | --tex | --text)
        generate=generate_text
        shift
        ;;
    -m | --m | --ma | --mar | --mark | --markd | --markdo | --markdow | --markdown)
        generate=generate_markdown
        shift
        ;;
    -g | --g | --gi | --git | --gith | --githu | --github | --github- | --github-l | github-li | github-lin | github-link | github-links)
        github_links=true
        shift
        ;;
    -a | --a | --ac | --acc | --acce | --acces | --access)
        test "$#" -ge 2 || {
            printf "error: %s requires an argument\n" "$1" >&2
            exit 1
        }
        access="$2"
        shift 2
        ;;
    --)
        shift
        break
        ;;
    - | [!-]*)
        break
        ;;
    -*)
        printf "error: invalid option '%s'\n" "$1" >&2
        exit 1
        ;;
    esac
done

# Regular expression matching at least one whitespace.
SPACE_RE='[[:space:]][[:space:]]*'

# Regular expression matching optional whitespace.
OPTIONAL_SPACE_RE='[[:space:]]*'

# The inverse of the above, must match at least one character
NOT_SPACE_RE='[^[:space:]][^[:space:]]*'

# Regular expression matching shell function or variable name.  Functions may
# use nearly every character.  See [issue #8].  Disallowed characters (hex,
# octal, then a description or a character):
#
#   00 000 null       01 001 SOH        09 011 Tab        0a 012 Newline
#   20 040 Space      22 042 Quote      23 043 #          24 044 $
#   26 046 &          27 047 Apostrophe 28 050 (          29 051 )
#   2d 055 Hyphen     3b 073 ;          3c 074 <          3d 075 =
#   3e 076 >          5b 133 [          5c 134 Backslash  60 140 Backtick
#   7c 174 |          7f 177 Delete
#
# Exceptions allowed as leading character:  \x3d and \x5b
# Exceptions allowed as secondary character: \x23 and \x2d
#
# Must translate to raw characters because Mac OS X's sed does not work with
# escape sequences.  All escapes are handled by printf.
#
# Must use a hyphen first because otherwise it is an invalid range expression.
#
# [issue #8]: https://github.com/tests-always-included/tomdoc.sh/issues/8
FUNC_NAME_RE=$(printf "[^-\\001\\011 \"#$&'();<>\\134\\140|\\177][^\\001\\011 \"$&'();<=>[\\134\\140|\\177]*")

# Regular expression matching variable names.  Similar to FUNC_NAME_RE.
# Variables are far more restrictive.
#
# Leading characters can be A-Z, _, a-z.
# Secondary characters can be 0-9, =, A-Z, _, a-z
VAR_NAME_RE='[A-Z_a-z][0-9=A-Z_a-z]*'

# Strip leading whitespace and '#' from TomDoc strings.
#
# Can not use \?, use \{0,1\} instead to preserve Mac support.
#
# Returns nothing.
uncomment() {
    sed -e "s/^$OPTIONAL_SPACE_RE#[[:space:]]\{0,1\}//"
}

# Generate the documentation for a shell function or variable in plain text
# format and write it to stdout.
#
# $1 - Function or variable name
# $2 - TomDoc string
#
# Returns nothing.
generate_text() {
    cat <<EOF
--------------------------------------------------------------------------------
$1

$(printf "%s" "$2" | uncomment)

EOF
}

# Generate the documentation for a shell function or variable in markdown format
# and write it to stdout.
#
# $1 - Function or variable name
# $2 - TomDoc string
# $3 - Line number of function or variable declaration (optional)
# $4 - GitHub repo URL of script file (optional)
#
# Returns nothing.
generate_markdown() {
    if test -n "$3" && test -n "$4"; then
        printf "%s\n" '[`'"$1"'`]'"($4#L$3)"
    else
        printf "%s\n" '`'"$1"'`'
    fi
    printf "%s" " $1 " | tr -c - -
    printf "\n\n"

    last=""
    did_newline=false
    last_was_option=false

    printf "%s\n" "$2" | uncomment | sed -e "s/$SPACE_RE$//" | while IFS='' read -r line; do
        if printf "%s" "$line" | grep -q "^$OPTIONAL_SPACE_RE$NOT_SPACE_RE$SPACE_RE-$SPACE_RE"; then
            # This is for arguments
            if ! $did_newline; then
                printf "\n"
            fi

            if printf "%s" "$line" | grep -q "^$NOT_SPACE_RE"; then
                printf "%s" "* $line"
            else
                # Careful - BSD sed always adds a newline
                printf "    * "
                printf "%s" "$line" | sed "s/^$SPACE_RE//" | tr -d "\n"
            fi

            last_was_option=true

            # shellcheck disable=SC2030

            did_newline=false
        else
            case "$line" in
            "")
                # Check for end of paragraph / section
                if ! $did_newline; then
                    printf "\n"
                fi

                printf "\n"
                did_newline=true
                last_was_option=false
                ;;

            "  "*)
                # Examples and option continuation
                if $last_was_option; then
                    # Careful - BSD sed always adds a newline
                    printf "%s" "$line" | sed "s/^ */ /" | tr -d "\n"
                    did_newline=false
                else
                    printf "  %s\n" "$line"
                    did_newline=true
                fi
                ;;

            "* "*)
                # A list should not continue a previous paragraph.
                printf "%s\n" "$line"
                did_newline=true
                ;;

            *)
                # Paragraph text (does not start with a space)
                case "$last" in
                "")
                    # Start a new paragraph - no space at the beginning
                    printf "%s" "$line"
                    ;;

                *)
                    # Continue this line - include space at the beginning
                    printf " %s" "$line"
                    ;;
                esac

                did_newline=false
                last_was_option=false
                ;;
            esac
        fi

        last="$line"
    done

    # shellcheck disable=SC2031

    if ! $did_newline; then
        printf "\n"
    fi
}

# Read lines from stdin, look for shell function or variable definition, and
# print function or variable name if found; otherwise, print nothing.
#
# Can not use \?, use \{0,1\} instead to preserve Mac support.
# Can not use \(a\|b\), use two patterns instead for Mac support.
#
# Returns nothing.
parse_code() {
    sed -n \
        -e "s/^$OPTIONAL_SPACE_RE\(function$SPACE_RE\)\{0,1\}\($FUNC_NAME_RE\)$OPTIONAL_SPACE_RE().*$/\2()/p" \
        -e "s/^$OPTIONAL_SPACE_RE\(export$SPACE_RE\)\{0,1\}\($VAR_NAME_RE\)=.*$/\2/p" \
        -e "s/^${OPTIONAL_SPACE_RE}export$SPACE_RE\($VAR_NAME_RE\).*$/\1/p" \
        -e "s/^$OPTIONAL_SPACE_RE:$SPACE_RE\${\($VAR_NAME_RE\):\{0,1\}=.*$/\1/p" \
        -e "s/^${OPTIONAL_SPACE_RE}declare$SPACE_RE\(-[a-zA-Z]*$SPACE_RE\)\{0,1\}\($VAR_NAME_RE\)=.*$/\2/p" \
        -e "s/^${OPTIONAL_SPACE_RE}declare$SPACE_RE\(-[a-zA-Z]*$SPACE_RE\)\{0,1\}\($VAR_NAME_RE\).*$/\2/p" \
        -e "s/^${OPTIONAL_SPACE_RE}typeset$SPACE_RE\(-[a-zA-Z]*$SPACE_RE\)\{0,1\}\($VAR_NAME_RE\)=.*$/\2/p" \
        -e "s/^${OPTIONAL_SPACE_RE}typeset$SPACE_RE\(-[a-zA-Z]*$SPACE_RE\)\{0,1\}\($VAR_NAME_RE\).*$/\2/p"
}

# Read lines from stdin, look for TomDoc'd shell functions and variables, and
# pass them to a generator for formatting.
#
# $1 - GitHub repo URL of script file (optional)
#
# Returns nothing.
parse_tomdoc() {
    doc=
    line_num=0
    while read -r line; do
        line_num=$((line_num+1))
        case "$line" in
        '# shellcheck'*)
            continue
            ;;

        '#' | '# '*)
            doc="$doc$line
"
            ;;
        *)
            test -n "$line" && test -n "$doc" && {
                # Match access level if given.
                test -n "$access" &&
                    case "$doc" in
                    "# $access:"*) ;;

                    *)
                        doc=
                        continue
                        ;;
                    esac

                name="$(printf "%s" "$line" | parse_code)"
                if $github_links; then
                    test -n "$name" && "$generate" "$name" "$doc" "$line_num" "$1"
                else
                    test -n "$name" && "$generate" "$name" "$doc"
                fi
            }
            doc=
            ;;
        esac
    done
}

if $github_links; then
    cwd=$(pwd)
    for file in "$@"; do
        file_url=
        if cd "$(dirname "$file")"; then
            if git rev-parse --is-inside-work-tree 1>/dev/null; then
                file_name=$(basename "$file")
                file_dir=$(pwd)

                repo_root=$(git rev-parse --show-toplevel)
                repo_root_unixfied_windows_prefix=$(printf "%s" "$repo_root" | sed -r "s|^([A-Z]):/|/\L\1/|")
                repo_subdir=$(printf "%s" "$file_dir" | sed -e "s|^$repo_root||" -e "s|^$repo_root_unixfied_windows_prefix||")

                remote_url=$(git config --get remote.origin.url)
                repo_url="$remote_url"
                # Remove possible SSH prefix in Git SSH URL
                repo_url=$(printf "%s" "$repo_url" | sed "s|^ssh://||")
                if echo "$repo_url" | grep -q "^[^:/]*@"; then
                    # Handling Git SSH URL
                    if ! printf "%s" "$repo_url" | grep -q ":[0-9]*/"; then
                        # SSH port not specified, so convert colon to slash
                        repo_url=$(printf "%s" "$repo_url" | sed "s|:|/|")
                    fi
                    # Convert from SSH to HTTPS scheme
                    repo_url=$(printf "%s" "$repo_url" | sed "s|^[^:/]*@|https://|")
                fi
                # Remove .git suffix
                repo_url=$(printf "%s" "$repo_url" | sed "s|\.[^/]*$||")

                branch_name=$(git rev-parse --abbrev-ref HEAD)

                file_url="$repo_url/blob/$branch_name$repo_subdir/$file_name"
            fi
            cd "$cwd"
        fi
        cat -- "$file" | parse_tomdoc "$file_url"
    done
else
    cat -- "$@" | parse_tomdoc
fi

:
