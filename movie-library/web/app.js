'use strict';

// ── State ─────────────────────────────────────────────────────────────────────
let allMovies = [];
let activeFilter = 'all';
let searchQuery = '';

const PLATFORM_LABELS = {
    netflix:  'Netflix',
    amazon:   'Amazon',
    google:   'Google',
    onedrive: 'OneDrive',
    dropbox:  'Dropbox',
};

const PLATFORM_ICONS = {
    netflix:  '🎬',
    amazon:   '📦',
    google:   '▶',
    onedrive: '☁',
    dropbox:  '📂',
};

// ── Boot ──────────────────────────────────────────────────────────────────────
document.addEventListener('DOMContentLoaded', () => {
    loadCatalog();

    document.getElementById('search-box').addEventListener('input', e => {
        searchQuery = e.target.value.trim().toLowerCase();
        renderGrid();
    });

    document.querySelectorAll('.filter-btn').forEach(btn => {
        btn.addEventListener('click', () => {
            activeFilter = btn.dataset.platform;
            document.querySelectorAll('.filter-btn').forEach(b => b.classList.remove('active'));
            btn.classList.add('active');
            renderGrid();
        });
    });

    // Close player on Escape
    document.addEventListener('keydown', e => {
        if (e.key === 'Escape') {
            closePlayer();
            closeModal();
        }
    });
});

// ── Data loading ──────────────────────────────────────────────────────────────
async function loadCatalog() {
    try {
        const res = await fetch('../cgi-bin/catalog.sh');
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        allMovies = await res.json();
        renderGrid();
    } catch (err) {
        showToast('Could not load catalog — is the server running?');
        console.error(err);
    }
}

// ── Rendering ─────────────────────────────────────────────────────────────────
function renderGrid() {
    const grid = document.getElementById('movie-grid');
    const filtered = allMovies.filter(m => {
        if (m.status === 'draft') return false;
        if (activeFilter !== 'all' && m.platform !== activeFilter) return false;
        if (searchQuery && !m.title.toLowerCase().includes(searchQuery)) return false;
        return true;
    });

    if (filtered.length === 0) {
        grid.innerHTML = `
            <div id="empty-state">
                <div style="font-size:3rem">🎞</div>
                <p>${searchQuery || activeFilter !== 'all'
                    ? 'No movies match your search or filter.'
                    : 'Your library is empty. Add a movie or run sync.'}</p>
            </div>`;
        return;
    }

    grid.innerHTML = filtered.map(movieCard).join('');
}

function movieCard(m) {
    const badge = PLATFORM_LABELS[m.platform] || m.platform;
    const icon  = PLATFORM_ICONS[m.platform] || '🎬';
    const canStream = (m.platform === 'onedrive' || m.platform === 'dropbox');
    const canLink   = !!m.external_url;

    const actionBtns = [];
    if (canStream) {
        actionBtns.push(`<button class="btn-play" onclick="playMovie('${esc(m.id)}','${esc(m.title)}')" aria-label="Play ${esc(m.title)}">&#9654; Play</button>`);
    }
    if (canLink || (!canStream && m.platform)) {
        const label = canStream ? 'Open' : `Watch`;
        actionBtns.push(`<button class="btn-watch" onclick="watchExternal('${esc(m.id)}')" aria-label="Watch ${esc(m.title)} on ${badge}">${label} on ${badge}</button>`);
    }
    if (!canStream && !canLink) {
        actionBtns.push(`<span style="color:var(--text-muted);font-size:0.8rem">No link set</span>`);
    }

    return `
    <article class="movie-card" role="listitem" tabindex="0"
             aria-label="${esc(m.title)}${m.year ? ', ' + m.year : ''}">
        <div class="card-thumb">
            <span aria-hidden="true">${icon}</span>
            <span class="platform-badge badge-${m.platform}">${badge}</span>
        </div>
        <div class="card-body">
            <div class="card-title">${esc(m.title)}</div>
            ${m.year ? `<div class="card-year">${m.year}</div>` : ''}
            <div class="card-actions">
                ${actionBtns.join('')}
                <button class="btn-edit" onclick="openEditModal('${esc(m.id)}')" aria-label="Edit ${esc(m.title)}" title="Edit">&#9998;</button>
                <button class="btn-delete" onclick="deleteMovie('${esc(m.id)}','${esc(m.title)}')" aria-label="Delete ${esc(m.title)}" title="Delete">&#128465;</button>
            </div>
        </div>
    </article>`;
}

function esc(s) {
    return String(s ?? '')
        .replace(/&/g, '&amp;')
        .replace(/"/g, '&quot;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;');
}

// ── Playback ──────────────────────────────────────────────────────────────────
async function playMovie(id, title) {
    try {
        const res = await fetch(`../cgi-bin/stream.sh?id=${encodeURIComponent(id)}`);
        const data = await res.json();
        if (data.error) { showToast(data.error); return; }
        if (data.external) {
            window.open(data.url, '_blank', 'noopener');
            return;
        }
        const overlay = document.getElementById('player-overlay');
        const video   = document.getElementById('video-el');
        document.getElementById('player-title').textContent = title;
        video.src = data.url;
        overlay.classList.add('open');
        video.focus();
    } catch (err) {
        showToast('Could not load stream URL.');
        console.error(err);
    }
}

async function watchExternal(id) {
    try {
        const res = await fetch(`../cgi-bin/stream.sh?id=${encodeURIComponent(id)}`);
        const data = await res.json();
        if (data.error) { showToast(data.error); return; }
        window.open(data.url, '_blank', 'noopener');
    } catch (err) {
        showToast('Could not open link.');
    }
}

function closePlayer() {
    const overlay = document.getElementById('player-overlay');
    const video   = document.getElementById('video-el');
    overlay.classList.remove('open');
    video.pause();
    video.src = '';
}

// ── Add / Edit modal ──────────────────────────────────────────────────────────
function openAddModal() {
    document.getElementById('modal-title').textContent = 'Add Movie';
    document.getElementById('movie-form').reset();
    document.getElementById('edit-id').value = '';
    document.getElementById('form-submit-btn').textContent = 'Add Movie';
    document.getElementById('csv-section').style.display = '';
    document.getElementById('save-draft-btn').style.display = '';
    document.getElementById('modal-overlay').classList.add('open');
    document.getElementById('f-title').focus();
}

function openEditModal(id) {
    const m = allMovies.find(x => x.id === id);
    if (!m) return;
    document.getElementById('modal-title').textContent = 'Edit Movie';
    document.getElementById('edit-id').value = m.id;
    document.getElementById('f-title').value = m.title ?? '';
    document.getElementById('f-year').value  = m.year  ?? '';
    document.getElementById('f-platform').value = m.platform ?? '';
    document.getElementById('f-url').value   = m.external_url ?? '';
    document.getElementById('f-notes').value = m.notes ?? '';
    document.getElementById('form-submit-btn').textContent = 'Save Changes';
    document.getElementById('csv-section').style.display = 'none';
    document.getElementById('save-draft-btn').style.display = 'none';
    document.getElementById('modal-overlay').classList.add('open');
    document.getElementById('f-title').focus();
}

function closeModal() {
    document.getElementById('modal-overlay').classList.remove('open');
}

async function submitMovieForm(e, asDraft = false) {
    if (e && e.preventDefault) e.preventDefault();

    const id       = document.getElementById('edit-id').value;
    const title    = document.getElementById('f-title').value.trim();
    const year     = parseInt(document.getElementById('f-year').value, 10) || 0;
    const platform = document.getElementById('f-platform').value;
    const url      = document.getElementById('f-url').value.trim();
    const notes    = document.getElementById('f-notes').value.trim();

    if (!title) { showToast('Title is required.'); return; }
    if (!platform) { showToast('Please select a platform.'); return; }

    const payload = { title, year, platform, external_url: url, notes };
    if (asDraft) payload.status = 'draft';

    try {
        if (id) {
            // Edit
            const res = await fetch('../cgi-bin/edit_movie.sh', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ id, ...payload }),
            });
            const updated = await res.json();
            if (updated.error) { showToast(updated.error); return; }
            const idx = allMovies.findIndex(m => m.id === id);
            if (idx !== -1) allMovies[idx] = updated;
            showToast('Movie updated.');
        } else {
            // Add
            const res = await fetch('../cgi-bin/add_movie.sh', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(payload),
            });
            const added = await res.json();
            if (added.error) { showToast(added.error); return; }
            allMovies.push(added);
            allMovies.sort((a, b) => a.title.localeCompare(b.title, undefined, { sensitivity: 'base' }));
            showToast(asDraft ? 'Saved as draft.' : `"${title}" added.`);
        }
    } catch (err) {
        showToast('Save failed — is the server running?');
        return;
    }

    closeModal();
    renderGrid();
}

// ── Delete ────────────────────────────────────────────────────────────────────
async function deleteMovie(id, title) {
    if (!confirm(`Remove "${title}" from your library?`)) return;
    try {
        const res = await fetch('../cgi-bin/delete_movie.sh', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ id }),
        });
        const data = await res.json();
        if (data.error) { showToast(data.error); return; }
        allMovies = allMovies.filter(m => m.id !== id);
        renderGrid();
        showToast(`"${title}" removed.`);
    } catch {
        showToast('Delete failed.');
    }
}

// ── CSV import ────────────────────────────────────────────────────────────────
async function importCSV() {
    const csv = document.getElementById('csv-area').value.trim();
    if (!csv) { showToast('Paste some CSV data first.'); return; }
    try {
        const res = await fetch('../cgi-bin/import_csv.sh', {
            method: 'POST',
            headers: { 'Content-Type': 'text/plain' },
            body: csv,
        });
        const result = await res.json();
        if (result.error) { showToast(result.error); return; }
        showToast(`Imported ${result.added} movies. Skipped ${result.skipped} duplicates.`);
        document.getElementById('csv-area').value = '';
        closeModal();
        await loadCatalog();
    } catch {
        showToast('Import failed.');
    }
}

function downloadSampleCSV() {
    const sample = `title,year,platform,url,notes
The Crown,2016,netflix,,Drama series
Interstellar,2014,amazon,https://www.amazon.co.uk/gp/video/detail/...,4K HDR
Oppenheimer,2023,google,,IMAX version
`;
    const blob = new Blob([sample], { type: 'text/csv' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'sample_movies.csv';
    a.click();
}

// ── Toast ─────────────────────────────────────────────────────────────────────
let toastTimer;
function showToast(msg, duration = 3500) {
    const el = document.getElementById('toast');
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), duration);
}
