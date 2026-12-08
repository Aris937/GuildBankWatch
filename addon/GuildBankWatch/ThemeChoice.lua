-- Guild Bank Watch - Le thème choisi dans le lanceur : "simple" ou "dore".
-- Livré sans choix depuis la 2.12.0 : le thème se choisit dans les Réglages de la fenêtre
-- (l'engrenage) et se garde dans la sauvegarde. Le lanceur réécrit ce fichier quand on y choisit
-- un thème ; l'addon reprend alors ce choix (Settings.lua).
local _, ns = ...
ns.ThemeChoice = nil
