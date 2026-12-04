status is-interactive; or return

# Keep the cursor an underscore; the terminal may reset it after a command
function __cursor_underscore --on-event fish_prompt --on-event fish_postexec
    printf '\e[4 q'
end
