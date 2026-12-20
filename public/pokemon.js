const builder = document.querySelector("#pokemon-builder");
const status = document.querySelector("#builder-status");
const fields = document.querySelector("#encode textarea");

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
    } catch (error) {
      status.textContent = error.message;
    }
  });
}

bind(document.querySelector("#defaults"), "defaults", fields);
bind(document.querySelector("#encode"), "encode", document.querySelector("#member-json"));
