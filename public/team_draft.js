const form = document.querySelector("#team-draft");
const game = form.elements.game;
const party = form.elements.party;
const draftGame = sessionStorage.getItem("party-draft-game");

function loadDraft() {
  const draft = sessionStorage.getItem(`party-draft:${game.value}`);
  if (draft) party.value = JSON.stringify(JSON.parse(draft), null, 2);
}

if (draftGame) game.value = draftGame;
loadDraft();
game.addEventListener("change", () => {
  party.value = "";
  loadDraft();
});
