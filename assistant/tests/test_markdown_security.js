globalThis.window = globalThis;
await import("../chat/ui/markdown.js");
const html = md.render('<img src="x"> [texto](javascript:void) [link](https://example.invalid/a_"x")\n\n```sh\necho hi\n```');
if (html.includes("<img") || html.includes('data-href="javascript:') ||
    !html.includes('data-href="https://example.invalid/') || !html.includes("<code>echo hi</code>")) {
  throw Error("Unexpected Markdown rendering");
}
console.log("Markdown security and code-block rendering passed");
