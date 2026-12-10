// Data the bot writes into this folder. Fetch it again whenever you want fresh numbers.
fetch("data.json").then(r => r.json()).then(d => { document.getElementById("value").textContent = d.value; });

const showScheme = () => { document.getElementById("scheme").textContent = window.hermit ? window.hermit.colorScheme : "no bridge"; };
showScheme();
// Fired when the phone switches between light and dark while the page is open.
window.addEventListener("hermit:theme", showScheme);

// Sends a message to the bot as if you had typed it, and closes the page.
document.getElementById("ask").onclick = () => window.hermit.send("What's on today?");
// Puts a value on the bot's status bar, if the owner lets mini apps do that. An empty value removes it.
// window.hermit.setStatus({ sample: "on" });
document.getElementById("close").onclick = () => window.hermit.close();
