// This action is a JavaScript action only to have post step. All logic is in bash scripts.
// Inputs are passed as environment variables without `-` since bash cannot read `INPUT_<NAME>` with `-` directly.
const { spawnSync } = require("node:child_process");
const path = require("node:path");

function input(name) {
	return process.env[`INPUT_${name.toUpperCase()}`] ?? "";
}

module.exports = function runBash(script) {
	const result = spawnSync("bash", [path.join(__dirname, script)], {
		stdio: "inherit",
		env: {
			...process.env,
			AUTHORIZED_KEYS: input("authorized-keys"),
			ACTOR: input("actor"),
			WAIT: input("wait"),
			WAIT_FOR_SESSIONS: input("wait-for-sessions"),
		},
	});
	if (result.error) throw result.error;
	process.exit(result.status ?? 1);
};
