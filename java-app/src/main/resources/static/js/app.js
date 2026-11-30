// Script for both pages. Plain JavaScript, no libraries.
//
// Start page: makes the four ID card buttons work.
// Pass page:  shows the end time in your local time and counts down.

const cardButtons = [...document.querySelectorAll('button[data-card]')];
if (cardButtons.length > 0) {
  setUpCardButtons(cardButtons);
}

const goodUntil = document.querySelector('#good-until');
if (goodUntil) {
  setUpCountdown(goodUntil);
}

// ---------- start page ------------------------------------------------------

function setUpCardButtons(buttons) {
  const status = document.querySelector('#status');

  const say = (text, kind) => {
    status.textContent = text;
    status.dataset.kind = kind;
  };

  // While we wait, every button is switched off, so only one card is shown at a time.
  const setBusy = (busy) => {
    for (const button of buttons) {
      button.disabled = busy;
    }
  };

  for (const button of buttons) {
    button.addEventListener('click', async () => {
      const card = button.dataset.card; // for example "teacher"
      const label = button.dataset.label ?? card; // for example "Teacher"

      setBusy(true);
      say(`Showing the ${label} card to the office. One moment.`, 'info');

      try {
        const response = await fetch(`/api/hall-pass/${encodeURIComponent(card)}`, {
          method: 'POST',
          headers: requestHeaders(),
          credentials: 'same-origin',
        });

        if (response.ok) {
          say('The office said yes. Opening the pass.', 'info');
          window.location.assign('/pass');
          return;
        }
        say(await problemText(response), 'error');
      } catch {
        say('This page could not reach the app. Check that it is still running, then try again.', 'error');
      }

      setBusy(false);
      // Put the keyboard focus back where it was, so keyboard users are not lost.
      button.focus();
    });
  }
}

// The server put a one-time CSRF token into the page (two <meta> tags).
// We send it back in a header. A different website cannot read our page,
// so it cannot know the token, so it cannot fake this request.
function requestHeaders() {
  const headers = { Accept: 'application/problem+json, application/json' };
  const name = metaContent('csrf-header');
  const token = metaContent('csrf-token');
  if (name && token) {
    headers[name] = token;
  }
  return headers;
}

function metaContent(name) {
  return document.querySelector(`meta[name="${name}"]`)?.content ?? '';
}

// Turns an error answer into one sentence a person can act on.
async function problemText(response) {
  if (response.status === 403) {
    return 'This page has been open too long. Reload it, then try again.';
  }
  try {
    const problem = await response.json();
    if (typeof problem.detail === 'string' && problem.detail !== '') {
      return `No pass. ${problem.detail}`;
    }
  } catch {
    // The answer was not JSON. Fall through to the plain message below.
  }
  return `No pass. The app answered with error ${response.status}.`;
}

// ---------- pass page -------------------------------------------------------

function setUpCountdown(timeElement) {
  const expiresAt = new Date(timeElement.dateTime);
  if (Number.isNaN(expiresAt.getTime())) {
    return;
  }

  // Replace "2026-01-01T12:05:00Z" with a clock time in the reader's own time zone.
  timeElement.textContent = expiresAt.toLocaleTimeString([], {
    hour: 'numeric',
    minute: '2-digit',
    second: '2-digit',
  });

  const timeLeft = document.querySelector('#time-left');
  const slip = document.querySelector('#slip');
  const stamp = document.querySelector('#stamp');
  let timer = 0;

  const tick = () => {
    const seconds = Math.round((expiresAt.getTime() - Date.now()) / 1000);

    if (seconds <= 0) {
      timeLeft.textContent = 'Time is up. This pass no longer works.';
      // Now it is worth telling screen-reader users, once.
      timeLeft.setAttribute('aria-live', 'polite');
      slip.classList.add('slip-expired');
      stamp.textContent = 'Expired';
      window.clearInterval(timer);
      return;
    }

    const minutes = Math.floor(seconds / 60);
    const rest = seconds % 60;
    timeLeft.textContent = minutes > 0 ? `${minutes} min ${rest} s left` : `${rest} s left`;
  };

  tick();
  timer = window.setInterval(tick, 1000);
}
