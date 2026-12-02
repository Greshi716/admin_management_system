#!/bin/sh
set -e

# Pass Render PORT to Spring Boot
if [ -n "$PORT" ]; then
    export SERVER_PORT="$PORT"
fi

# Convert a postgres:// DATABASE_URL (Supabase, Neon, Render) to Spring Boot JDBC settings.
# Skipped when SPRING_DATASOURCE_URL is already set, so the JDBC settings can also be given directly.
urldecode() {
    printf '%s' "$1" | awk '{
        out = ""; hex = "0123456789abcdef"; s = $0
        while (match(s, /%[0-9A-Fa-f][0-9A-Fa-f]/)) {
            h = tolower(substr(s, RSTART + 1, 2))
            out = out substr(s, 1, RSTART - 1) sprintf("%c", (index(hex, substr(h, 1, 1)) - 1) * 16 + index(hex, substr(h, 2, 1)) - 1)
            s = substr(s, RSTART + 3)
        }
        printf "%s", out s
    }'
}

if [ -n "$DATABASE_URL" ] && [ -z "$SPRING_DATASOURCE_URL" ]; then
    URL_WITHOUT_PROTO="${DATABASE_URL#*://}"

    # user:password is everything before the LAST '@' (a password may contain '@')
    case "$URL_WITHOUT_PROTO" in
        *@*)
            USERPASS="${URL_WITHOUT_PROTO%@*}"
            HOSTPORTDB="${URL_WITHOUT_PROTO##*@}"
            export SPRING_DATASOURCE_USERNAME="$(urldecode "${USERPASS%%:*}")"
            export SPRING_DATASOURCE_PASSWORD="$(urldecode "${USERPASS#*:}")"
            ;;
        *)
            HOSTPORTDB="$URL_WITHOUT_PROTO"
            ;;
    esac

    HOSTPORT="${HOSTPORTDB%%/*}"
    DBNAME="${HOSTPORTDB#*/}"
    DBNAME="${DBNAME%%\?*}"
    [ -z "$DBNAME" ] && DBNAME=postgres

    JDBC_PARAMS="sslmode=require"
    # Supabase transaction pooler (port 6543) does not support server-side prepared statements
    case "$HOSTPORT" in
        *:6543) JDBC_PARAMS="$JDBC_PARAMS&prepareThreshold=0" ;;
    esac

    export SPRING_DATASOURCE_URL="jdbc:postgresql://${HOSTPORT}/${DBNAME}?${JDBC_PARAMS}"
    echo "[CampusFlow] Database: ${HOSTPORT}/${DBNAME} as ${SPRING_DATASOURCE_USERNAME:-<no user>}"
fi

# In the background, monitor for credentials-first-run.txt and print to container logs
(
    DATA_DIR="${CAMPUSFLOW_DATA_DIR:-./data}"
    CRED_FILE="$DATA_DIR/credentials-first-run.txt"
    for i in $(seq 1 30); do
        if [ -f "$CRED_FILE" ]; then
            echo ""
            echo "=================================================================="
            echo " [CampusFlow] FIRST RUN ADMIN CREDENTIALS DETECTED:"
            cat "$CRED_FILE"
            echo "=================================================================="
            echo ""
            break
        fi
        sleep 2
    done
) &

exec "$@"
