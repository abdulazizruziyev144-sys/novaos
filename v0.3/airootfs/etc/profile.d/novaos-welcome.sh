# shellcheck shell=sh
# Show the NovaOS welcome once per interactive login.
case $- in
    *i*)
        if [ -z "${NOVA_WELCOME_SHOWN:-}" ] && [ -x /usr/local/bin/novaos-welcome ]; then
            /usr/local/bin/novaos-welcome || :
            export NOVA_WELCOME_SHOWN=1
        fi
        ;;
esac
