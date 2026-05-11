# Unified Movie Library

A self-hosted web app that brings your movies from **OneDrive**, **Dropbox**, **Netflix**, **Amazon Prime**, and **Google Play** into a single alphabetically sorted library — accessible on any TV, phone, or laptop on your home network.

## What it does

| Platform | How it works |
|---|---|
| OneDrive | Auto-discovered via Microsoft Graph API — videos stream in-browser |
| Dropbox | Auto-discovered via Dropbox API — videos stream in-browser |
| Netflix | Manual entry or CSV import — "Watch on Netflix" button opens the title |
| Amazon Prime | Manual entry or CSV import — "Watch on Amazon" button opens the title |
| Google Play | Manual entry or CSV import — "Watch on Google" button opens the title |

## Requirements

- Linux/macOS with Bash 4+
- `curl`, `jq`, `python3` (all standard on Ubuntu)
- `openssl` (for Dropbox PKCE — usually pre-installed)

## Quick start

```bash
cd movie-library
./setup.sh       # First-time wizard: connects OneDrive/Dropbox, sets port
./server.sh      # Starts the web server
```

Then open **http://localhost:8080** in your browser, or on your TV open **http://\<your-computer-ip\>:8080**.

## Adding Netflix / Amazon / Google movies

**Option 1 — Web form**: Click **+ Add Movie** in the app, fill in title, year, platform, and an optional link to the title on that platform's website.

**Option 2 — CSV import**: Click **+ Add Movie**, scroll to the CSV section, and paste (or upload) a CSV in the format:

```
title,year,platform,url,notes
The Crown,2016,netflix,,
Interstellar,2014,amazon,https://www.amazon.co.uk/gp/video/detail/...,4K
```

See `import/sample.csv` for a full example. You can also import from the command line:

```bash
./manage.sh import my_movies.csv
```

**Option 3 — Skip and add later**: In the web form, click **Save Draft** to save an incomplete entry. It won't appear in your library until you edit it and save it properly.

## Command-line management

```bash
./manage.sh add                 # Add a movie interactively
./manage.sh edit <id>           # Edit a movie
./manage.sh delete <id>         # Remove a movie
./manage.sh list                # Print all movies
./manage.sh list netflix        # Filter by platform
./manage.sh import movies.csv   # Bulk import
./manage.sh sync                # Re-scan OneDrive and Dropbox
```

## Setting up OneDrive (Azure App Registration)

1. Visit [Azure App Registrations](https://portal.azure.com/#blade/Microsoft_AAD_RegisteredApps/ApplicationsListBlade)
2. **New registration** → Name: *Movie Library* → Accounts: *Personal Microsoft accounts only*
3. **Authentication** → Add a platform → Web → Redirect URI: `http://localhost:8080/callback`
4. **Certificates & secrets** → New client secret → copy the value
5. Copy the **Application (client) ID** from the Overview page
6. Run `./setup.sh` and enter those values when prompted

## Setting up Dropbox

1. Visit [Dropbox App Console](https://www.dropbox.com/developers/apps/create)
2. **Scoped access** → **Full Dropbox** → name it *Movie Library*
3. **Permissions** tab → enable `files.metadata.read` and `files.content.read`
4. **Settings** tab → Add redirect URI: `http://localhost:8080/callback`
5. Note the **App key** and **App secret**
6. Run `./setup.sh` and enter those values when prompted

## Security

- OAuth 2.0 is used for all cloud connections — your passwords are never stored
- Tokens are saved in `tokens/` (mode 600/700) and excluded from git
- The server only listens on your local network — it is not exposed to the internet
- All CGI endpoints sanitise input before use

## TV access

On your Smart TV's browser, navigate to `http://<your-computer-ip>:8080`. The interface is designed with large touch targets and keyboard/remote navigation in mind.

To find your computer's IP address: run `hostname -I` in a terminal, or check your router's device list. The startup message from `server.sh` also prints it for you.
