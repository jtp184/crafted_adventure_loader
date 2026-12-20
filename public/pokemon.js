const builder = document.querySelector("#pokemon-builder");
const status = document.querySelector("#builder-status");
const fields = document.querySelector("#encode textarea");
const addToDraft = document.querySelector("#add-to-draft");
const memberJson = document.querySelector("#member-json");

function bind(form, action, output) {
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    status.textContent = "";
    try {
      const response = await fetch(`/pokemon/${builder.dataset.game}/${action}`, {
        method: "POST",
        body: new URLSearchParams(new FormData(form))
      });
      if (!response.ok) {
        status.textContent = await response.text();
        return;
      }
      output.value = JSON.stringify(await response.json(), null, 2);
      if (output === memberJson) addToDraft.disabled = false;
    } catch (error) {
      status.textContent = error.message;
    }
  });
}

bind(document.querySelector("#defaults"), "defaults", fields);
bind(document.querySelector("#encode"), "encode", memberJson);

addToDraft.addEventListener("click", () => {
  const game = builder.dataset.game;
  const key = `party-draft:${game}`;
  const party = JSON.parse(sessionStorage.getItem(key) || "[]");
  if (party.length >= 6) {
    status.textContent = "The team draft already contains six Pokémon.";
    return;
  }
  party.push(JSON.parse(memberJson.value));
  sessionStorage.setItem(key, JSON.stringify(party));
  sessionStorage.setItem("party-draft-game", game);
  addToDraft.disabled = true;
  status.textContent = `Added to team draft. ${party.length} of 6 slots used.`;
});
