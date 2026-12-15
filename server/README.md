# Avenzia Music V2 — serveur preview
Node 22+, npm install, npm run build, ADMIN_TOKEN=<random 32+ chars> npm start.
Import egg deployment/pterodactyl/egg-avenzia-music.json dans Nests > Import Egg. Choisir une allocation, définir ADMIN_TOKEN (openssl rand -hex 32), installer et démarrer. Configurer HTTPS via reverse proxy et limite upload 110 Mo.
IMPORTANT: catalogue publié accessible sans authentification. Réserver ce prototype à un réseau privé/VPN ou protéger le site entier au reverse proxy. Importer uniquement des fichiers autorisés.
Admin /admin : saisir le jeton, importer, compléter titre/artiste/album/pochette, publier. Les images sont recadrées 800x800. Données persistantes dans DATA_DIR, à sauvegarder. PWA Safari: Partager > Sur l'écran d'accueil. Les téléchargements utilisent le cache navigateur, susceptible d'être purgé.
Profil local uniquement; comptes, playlists synchronisées, Discord et Smart Mix non livrés dans cette preview. Ne pas exposer en production sans contrôle d'accès.
