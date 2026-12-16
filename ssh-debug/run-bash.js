// This action is a JavaScript action only to have post step. All logic is in bash scripts.
// Inputs are passed as environment variables without `-` since bash cannot read `INPUT_<NAME>` with `-` directly.
const { spawn } = require("node:child_process");
const path = require("node:path");

function input(name) {
	return process.env[`INPUT_${name.toUpperCase()}`] ?? "";
}

module.exports = function runBash(script) {
	const child = spawn("bash", [path.join(__dirname, script)], {
		stdio: "inherit",
		env: {
			...process.env,
			AUTHORIZED_KEYS: input("authorized-keys"),
			ACTOR: input("actor"),
			WAIT: input("wait"),
			WAIT_FOR_SESSIONS: input("wait-for-sessions"),
		},
	});
	// the runner sends signals only to node on cancellation
	for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, () => child.kill("SIGTERM"));
	child.on("error", (error) => { throw error; });
	child.on("exit", (code) => process.exit(code ?? 1));
};
