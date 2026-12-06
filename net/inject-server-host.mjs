// Writes the server address into the page at publish. The page source holds none, and a page without one
// must never be published, so an empty or malformed host, or a page without the empty server meta, stops
// the publish. Used by every publish workflow.
// Run: SERVER_HOST=<host[:port]> node net/inject-server-host.mjs index.html

import fs from "node:fs";

const EMPTY_META = '<meta name="hidama-server" content="" />';
const HOST = /^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?$/;

export function injectServerHost(p_page, p_host) {
	if (!HOST.test(p_host ?? "")) throw new Error(`not a server host: ${JSON.stringify(p_host)}`);
	if (!p_page.includes(EMPTY_META)) throw new Error("the page has no empty hidama-server meta");
	return p_page.replace(EMPTY_META, `<meta name="hidama-server" content="${p_host}" />`);
}

if (import.meta.url === `file://${process.argv[1]}`) {
	const path = process.argv[2];
	try {
		fs.writeFileSync(path, injectServerHost(fs.readFileSync(path, "utf8"), process.env.SERVER_HOST));
	} catch (error) {
		console.error(`::error::${error.message}. Set the variable CUBE_SANDBOX_SERVER_HOST to the server host name.`);
		process.exit(1);
	}
}
