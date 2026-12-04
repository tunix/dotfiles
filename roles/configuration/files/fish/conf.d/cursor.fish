status is-interactive; or return

# İmleci _ (underscore) şeklinde tut; terminal komut sonrası sıfırlayabilir
function __cursor_underscore --on-event fish_prompt --on-event fish_postexec
    printf '\e[4 q'
end
