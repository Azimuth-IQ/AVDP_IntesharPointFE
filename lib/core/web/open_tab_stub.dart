/// Whether this platform can open a route in a new browser tab.
bool get canOpenInNewTab => false;

/// Opens [route] (e.g. `/hq/batch`) in a new browser tab. Nothing happens outside the web.
void openInNewTab(String route) {}
