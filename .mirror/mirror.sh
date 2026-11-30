#!/usr/bin/env bash
# Espelha a contagem diária de contribuições de outra conta do GitHub
# como commits vazios (sem código, sem nomes de repositório) neste repositório.
# Sem estado: o que já foi espelhado é lido do próprio git log.
set -euo pipefail

: "${SOURCE_TOKEN:?SOURCE_TOKEN não definido}"
: "${AUTHOR_NAME:?}" "${AUTHOR_EMAIL:?}"
TZ_OFFSET="${TZ_OFFSET:--03:00}"
PREFIX="mirror:"

query='{"query":"{ viewer { login contributionsCollection { contributionCalendar { weeks { contributionDays { date contributionCount } } } } } }"}'
resp=$(curl -fsS -X POST https://api.github.com/graphql \
  -H "Authorization: bearer ${SOURCE_TOKEN}" -d "$query")

if echo "$resp" | jq -e '.errors' >/dev/null; then
  echo "Erro na API:"; echo "$resp" | jq '.errors'; exit 1
fi
echo "Origem: $(echo "$resp" | jq -r '.data.viewer.login')"

# Dias com contribuições na origem: "YYYY-MM-DD N"
echo "$resp" | jq -r '.data.viewer.contributionsCollection.contributionCalendar.weeks[].contributionDays[]
  | select(.contributionCount > 0) | "\(.date) \(.contributionCount)"' > /tmp/source.txt

# Quantos commits de espelho já existem por dia
git log --format='%s' --grep="^${PREFIX} " | awk '{print $2}' | sort | uniq -c \
  | awk '{print $2" "$1}' > /tmp/mirrored.txt

git config user.name  "$AUTHOR_NAME"
git config user.email "$AUTHOR_EMAIL"

total=0
while read -r day count; do
  have=$(awk -v d="$day" '$1==d{print $2}' /tmp/mirrored.txt); have=${have:-0}
  missing=$(( count - have ))
  for (( i=1; i<=missing; i++ )); do
    n=$(( have + i ))
    ts="${day}T12:$(printf '%02d' $(( n % 60 ))):00${TZ_OFFSET}"
    GIT_AUTHOR_DATE="$ts" GIT_COMMITTER_DATE="$ts" \
      git commit --allow-empty --quiet -m "${PREFIX} ${day} #${n}"
    total=$(( total + 1 ))
  done
done < /tmp/source.txt

echo "Commits novos: ${total}"
echo "created=${total}" >> "${GITHUB_OUTPUT:-/dev/null}"
