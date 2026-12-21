# SECRET-VALUE: a key that ends in password, secret, token or api key has a literal value.
# SECRET-PRIVATE-KEY: a PEM private key block. values are never printed

FNR == 1 {
    prevRawLine = ""
    isCode = (FILENAME ~ /\.(h|hpp|c|cpp|cc)$/)
}

{
    rawLine = $0
    sub(/\r$/, "", rawLine)
    if (rawLine ~ /^-----BEGIN [A-Z ]*PRIVATE KEY-----/) {
        report("SECRET-PRIVATE-KEY", "private key is committed", "replace the key, remove the file from the repository and read it from a path outside the repository")
    } else if (rawLine !~ /^[ \t]*(#|;|\/\/|\*)/) {
        checkValue(rawLine)
    }
    prevRawLine = (rawLine ~ /^[ \t]*(#|;|\/\/)/) ? rawLine : ""
}

END {
    finish()
}

function checkValue(text,    lower, key, value, isPassword, quotes) {
    lower = tolower(text)
    if (!match(lower, /[a-z0-9_.-]*(password|passwd|passphrase|secret|token|api_?key)"?[ \t]*(\[[a-z0-9_ ]*\])?[ \t]*[:=][ \t]*/)) {
        return
    }
    key = substr(text, RSTART, RLENGTH)
    value = substr(text, RSTART + RLENGTH)
    # "... password=" + value builds a log line. the key is inside a string literal, not assigned
    quotes = substr(text, 1, RSTART - 1)
    if (isCode && gsub(/"/, "", quotes) % 2 == 1 && index(key, "\"") == 0) {
        return
    }
    sub(/[^A-Za-z0-9_.-].*$/, "", key)
    isPassword = (tolower(key) ~ /(password|passwd|passphrase)$/)
    if (isCode && value !~ /^"/) {
        return
    }
    if (value ~ /^["']/) {
        value = substr(value, 2)
        sub(/["'].*$/, "", value)
    } else {
        sub(/[ \t]+[#;].*$/, "", value)
        sub(/[ \t,]+$/, "", value)
    }
    if (isPlaceholder(value) || (!isPassword && length(value) < 8)) {
        return
    }
    report("SECRET-VALUE", "key " key " has a literal value", "if the value is real, replace it first, because it stays in the git history. then leave the key empty and read the value from an environment variable or a file outside the repository")
}

# empty values, references and names that say the value is not real
function isPlaceholder(value) {
    if (value == "" || value ~ /^[=<${!\[&*%]/ || value ~ /^[*xX.-]+$/) {
        return 1
    }
    return tolower(value) ~ /^(null|none|true|false|string|change[_-]?me.*|your[_-].*|example.*|placeholder.*)$/
}
