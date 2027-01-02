// The example of the location window: a dinner from 20:00 to 22:00. The slider counts
// minutes from 18:00. The real rule is private.location_window_open(), in the database.

const windowOpens = 60; // 19:00, one hour before the dinner
const windowCloses = 300; // 23:00, one hour after its end
const leaves = 90; // 19:30
const arrives = 125; // 20:05

/** What someone sees at a given minute: where Ana is (0 to 1, or null) and why. */
function view(minute, isMember) {
  // Like in the database, the opening minute is in and the closing one is out.
  const isOpen = minute >= windowOpens && minute < windowCloses;
  if (!isMember) {
    return { progress: null, text: "No ves nada, ni ahora ni nunca: no eres del grupo." };
  }
  if (minute < windowOpens) {
    return { progress: null, text: "Aún no. Hasta las 19:00 nadie puede compartir su ubicación." };
  }
  if (!isOpen) {
    return {
      progress: null,
      text: "Cerrado. Ya nadie del grupo ve la posición de Ana, y se borra en un minuto.",
    };
  }
  if (minute < leaves) {
    return { progress: 0, text: "Ana ya comparte su ubicación, pero todavía no ha salido." };
  }
  if (minute < arrives) {
    return {
      progress: (minute - leaves) / (arrives - leaves),
      text: `Ana está de camino. Le quedan ${arrives - minute} minutos.`,
    };
  }
  return { progress: 1, text: "Ana ha llegado." };
}

function formatTime(minute) {
  const hours = 18 + Math.floor(minute / 60);
  return `${hours}:${String(minute % 60).padStart(2, "0")}`;
}

const time = document.querySelector("#time");
const controls = document.querySelector("#controls");
const clock = document.querySelector("#clock");
const status = document.querySelector("#status");
const route = document.querySelector("#route");
const ana = document.querySelector("#ana");

function update() {
  const minute = Number(time.value);
  const viewer = controls.querySelector("input[name=viewer]:checked").value;
  const { progress, text } = view(minute, viewer === "member");

  clock.textContent = formatTime(minute);
  // Screen readers say this instead of the number of minutes.
  time.setAttribute("aria-valuetext", formatTime(minute));
  // Written only when it changes, or screen readers would repeat it.
  if (status.textContent !== text) status.textContent = text;

  ana.style.display = progress === null ? "none" : "";
  if (progress !== null) {
    const point = route.getPointAtLength(route.getTotalLength() * progress);
    ana.setAttribute("transform", `translate(${point.x} ${point.y})`);
  }
}

controls.addEventListener("input", update);
controls.hidden = false;
update();
