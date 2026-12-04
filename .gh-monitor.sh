#!/usr/bin/env bash
# Poll one Actions run until it finishes; print job state changes and, on
# failure, the tail of each failed job's log.
set -uo pipefail

RUN=${1:?usage: monitor.sh <run-id>}
REPO=adaier1/honk-opkg-apk
TOKEN=$(printf 'protocol=https\nhost=github.com\n\n' | git credential fill 2>/dev/null | sed -n 's/^password=//p')
API=https://api.github.com/repos/$REPO
prev=""
deadline=$(($(date +%s) + 3600))

api() {
	curl -sS --retry 3 -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"
}

table() {
	api "$API/actions/runs/$RUN/jobs" | node -e '
let s="";
process.stdin.on("data", d => s += d).on("end", () => {
	const j = JSON.parse(s);
	const rows = [];
	for (const x of j.jobs) {
		const bad = (x.steps || []).filter(st => st.conclusion && st.conclusion !== "success" && st.conclusion !== "skipped");
		rows.push(x.name + " | " + x.status + (x.conclusion ? " " + x.conclusion : "") +
			(bad.length ? "  << " + bad.map(st => st.name + ":" + st.conclusion).join(", ") : ""));
	}
	console.log(rows.join("\n"));
	console.log("###" + (j.jobs.length > 0 && j.jobs.every(x => x.status === "completed") ? "done" : "running"));
});'
}

for ((;;)); do
	out=$(table)
	body=${out%###*}
	flag=${out##*###}
	if [ "$body" != "$prev" ]; then
		echo "=== $(date +%H:%M:%S) ==="
		echo "$body"
		prev=$body
	fi
	if [ "$flag" = done ]; then
		echo "=== finished $(date +%H:%M:%S) ==="
		api "$API/actions/runs/$RUN/jobs" | node -e '
let s="";
process.stdin.on("data", d => s += d).on("end", () => {
	const j = JSON.parse(s);
	for (const x of j.jobs)
		if (x.conclusion && x.conclusion !== "success")
			console.log(x.name + " " + x.conclusion + " " + x.id);
});' | while read -r name concl id; do
			echo "--- log tail: $name ($concl) ---"
			TOKEN="$TOKEN" JOB="$id" node -e '
const t=process.env.TOKEN, j=process.env.JOB;
fetch("https://api.github.com/repos/adaier1/honk-opkg-apk/actions/jobs/"+j+"/logs",{headers:{Authorization:"Bearer "+t}})
 .then(r=>r.text()).then(x=>{
   const lines=x.split("\n");
   const i=lines.findIndex(l=>/##\[error\]/.test(l));
   console.log(lines.slice(Math.max(0,i-12), i+2).map(l=>l.replace(/^\S+Z /,"")).join("\n"));
 });'
		done
		exit 0
	fi
	if (($(date +%s) > deadline)); then
		echo "=== monitoring timeout, run still going ==="
		exit 2
	fi
	sleep 45
done
