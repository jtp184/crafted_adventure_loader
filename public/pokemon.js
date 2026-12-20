const builder = document.querySelector("#pokemon-builder");
const encode = document.querySelector("#encode");
const fields = encode.elements.fields;
const addToDraft = document.querySelector("#add-to-draft");
const memberJson = document.querySelector("#member-json");
const draftCount = document.querySelector("#draft-count");
const draftStatus = document.querySelector("#builder-status");
const game = builder.dataset.game;
const draftKey = `party-draft:${game}`;

function readDraft() {
  return JSON.parse(sessionStorage.getItem(draftKey) || "[]");
}

function showDraftCount() {
  const slots = readDraft().length;
  draftCount.textContent = `${slots} of 6 slots used in your ${game} draft.`;
  addToDraft.disabled = !memberJson.value || slots >= 6;
}

function clearEncodedMember() {
  memberJson.value = "";
  draftStatus.textContent = "";
  document.querySelector("#encode-status").textContent = "";
  showDraftCount();
}

function bind(form, action, output, notice, onSuccess) {
  const button = form.querySelector("button");
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const parameters = new URLSearchParams(new FormData(form));
    button.disabled = true;
    notice.textContent = "Working…";
    notice.removeAttribute("data-error");

    try {
      const response = await fetch(`/pokemon/${game}/${action}`, {
        method: "POST",
        headers: { Accept: "application/json" },
        body: parameters
      });

      if (parameters.toString() !== new URLSearchParams(new FormData(form)).toString()) {
        notice.textContent = "Fields changed. Submit again to use the updated values.";
        return;
      }

      if (!response.ok) {
        const message = await response.text();
        throw new Error(message);
      }

      output.value = JSON.stringify(await response.json(), null, 2);
      onSuccess();
    } catch (error) {
      notice.dataset.error = "";
      notice.textContent = error.message;
    } finally {
      button.disabled = false;
    }
  });
}

const defaultsStatus = document.querySelector("#defaults-status");
bind(document.querySelector("#defaults"), "defaults", fields, defaultsStatus, () => {
  clearEncodedMember();
  defaultsStatus.textContent = "Defaults filled in Fields JSON.";
});

const encodeStatus = document.querySelector("#encode-status");
bind(encode, "encode", memberJson, encodeStatus, () => {
  showDraftCount();
  encodeStatus.textContent = "Record encoded.";
});

encode.addEventListener("input", clearEncodedMember);

addToDraft.addEventListener("click", () => {
  const party = readDraft();
  if (party.length >= 6) {
    showDraftCount();
    return;
  }
  party.push(JSON.parse(memberJson.value));
  sessionStorage.setItem(draftKey, JSON.stringify(party));
  sessionStorage.setItem("party-draft-game", game);
  addToDraft.disabled = true;
  draftCount.textContent = `${party.length} of 6 slots used in your ${game} draft.`;
  draftStatus.textContent = "Pokémon added. Return to teams to save your draft.";
});

showDraftCount();

const species = document.querySelector("#defaults").elements.species;
const portrait = document.querySelector("#species-portrait");
const portraitImage = portrait.querySelector("img");

function showPortrait() {
  const url = species.selectedOptions[0]?.dataset.portrait;
  portrait.hidden = !url;
  if (url) portraitImage.src = url;
  else portraitImage.removeAttribute("src");
}

species.addEventListener("change", showPortrait);
showPortrait();
