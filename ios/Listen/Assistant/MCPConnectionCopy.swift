import Foundation

/// App-owned connection labels follow the UI locale. Service titles/descriptions
/// remain literal server data; this does not translate or reinterpret tool identities.
struct MCPConnectionCopy {
    static let languagePreferenceKey = "mcpInterfaceLanguage"
    enum Preference: String, CaseIterable, Identifiable {
        case system, de, en
        var id: String { rawValue }
    }
    let german: Bool
    init(locale: Locale, preference: Preference = .system) {
        german = preference == .de || (preference == .system && locale.language.languageCode?.identifier == "de")
    }

    enum Label {
        case addServer, section, sectionHelp, server, name, endpoint, httpNotice, revision, token
        case clearToken, tokenHelp, check, checking, unavailable, technicalDetails, toolName, capability
        case withoutConfirmation, confirmationHelp, alwaysRequire, requiredHelp, removePermission
        case permissions, permissionsHelp, removeConnection, title, cancel, save
        case endpointError, authenticationError, unavailableError, unsupportedError, invalidResponseError
        case tooLargeError, remoteError, checkError, removeError, saveError
        case interfaceLanguage, systemLanguage
    }

    func text(_ label: Label) -> String {
        let pair: (String, String)
        switch label {
        case .interfaceLanguage: pair = ("Sprache der Werkzeugverwaltung", "Tool settings language")
        case .systemLanguage: pair = ("Systemeinstellung", "System default")
        case .addServer: pair = ("Verbindung hinzufügen", "Add connection")
        case .section: pair = ("Werkzeuge für den Sprachassistenten", "Voice assistant tools")
        case .sectionHelp: pair = ("Verbinde deinen eigenen Dienst über HTTPS oder im lokalen Netzwerk über HTTP. Wähle hier seine Werkzeuge aus. Die lokalen IDs für dein Sprachassistenten-System findest du unter Technische Details. Jede Verwendung braucht eine Bestätigung, sofern du sie nicht ausdrücklich vorab erlaubst.", "Connect your own service over HTTPS or use HTTP on your local network. Choose its tools here. Their local IDs for your voice assistant system are under Technical details. Each use asks for confirmation unless you explicitly allow it beforehand.")
        case .server: pair = ("Verbindung", "Connection")
        case .name: pair = ("Name", "Name")
        case .endpoint: pair = ("Server-Adresse", "Server address")
        case .httpNotice: pair = ("Bei HTTP werden Server-Token und Werkzeugdaten im lokalen Netzwerk unverschlüsselt übertragen.", "HTTP sends the server token and tool data unencrypted on your local network.")
        case .revision: pair = ("Protokollversion", "Protocol version")
        case .token: pair = ("Server-Token (optional)", "Server token (optional)")
        case .clearToken: pair = ("Gespeicherten Token entfernen", "Remove saved token")
        case .tokenHelp: pair = ("Ein leeres Token-Feld behält den gespeicherten Token. Bei einer anderen Server-Adresse wird er entfernt.", "An empty token field keeps the existing token. Changing the server address clears it.")
        case .check: pair = ("Verbindung prüfen und Werkzeuge laden", "Check connection and load tools")
        case .checking: pair = ("Verbindung wird geprüft …", "Checking connection…")
        case .unavailable: pair = ("Nicht verfügbar: Dieses Werkzeug benötigt ein Schema oder eine MCP-Funktion, die diese Listen-Version nicht unterstützt.", "Unavailable: this tool needs a schema or MCP feature not supported by this version of Listen.")
        case .technicalDetails: pair = ("Technische Details", "Technical details")
        case .toolName: pair = ("Werkzeugname auf dem Server", "Server tool name")
        case .capability: pair = ("Lokale ID für ein System", "Local ID for a system")
        case .withoutConfirmation: pair = ("Ohne Rückfrage erlauben", "Allow without asking each time")
        case .confirmationHelp: pair = ("Wenn eingeschaltet, darf dieses Werkzeug für alle seine Ziele ohne erneute Bestätigung verwendet werden.", "When enabled, this tool may be used for any of its targets without another confirmation.")
        case .alwaysRequire: pair = ("Immer erforderliche Angaben", "Always require")
        case .requiredHelp: pair = ("Fehlt eine erforderliche Angabe oder ist sie leer, wird der Aufruf nicht gesendet. So wird nicht versehentlich die weiteste Standardauswahl des Servers verwendet.", "A call without a value for a required detail is not sent, so it cannot fall back to the server's broadest default.")
        case .removePermission: pair = ("Freigabe entfernen", "Remove permission")
        case .permissions: pair = ("Freigegebene Werkzeuge", "Tools you allow")
        case .permissionsHelp: pair = ("Die lokale ID verbindet ein System mit diesem Werkzeug; sie ist kein Zugangsschlüssel. Nur Systeme, die diese ID anfordern, können das Werkzeug verwenden. Titel und Beschreibungen stammen vom Server. Änderungen gelten ab dem nächsten Gespräch.", "A local ID binds a system to this tool; it is not a credential. Only systems requesting that ID can use the tool. Titles and descriptions come from the server. Changes apply to the next conversation.")
        case .removeConnection: pair = ("Verbindung entfernen", "Remove connection")
        case .title: pair = ("Werkzeugverbindung", "Tool connection")
        case .cancel: pair = ("Abbrechen", "Cancel")
        case .save: pair = ("Speichern", "Save")
        case .endpointError: pair = ("Verwende HTTPS oder für einen lokalen MCP-Server HTTP.", "Use HTTPS, or HTTP for a local network or loopback MCP server.")
        case .authenticationError: pair = ("Der MCP-Server benötigt einen gültigen Server-Token.", "The MCP server requires a valid server token.")
        case .unavailableError: pair = ("Der MCP-Server ist nicht erreichbar.", "The MCP server could not be reached.")
        case .unsupportedError: pair = ("Diese MCP-Funktion oder das Werkzeugschema wird von dieser Listen-Version nicht unterstützt.", "This MCP feature or tool schema is not supported by this version of Listen.")
        case .invalidResponseError: pair = ("Der MCP-Server hat eine ungültige oder unvollständige Antwort geliefert.", "The MCP server returned an invalid or incomplete response.")
        case .tooLargeError: pair = ("Die Antwort des MCP-Servers ist zu groß.", "The MCP response exceeded the supported size.")
        case .remoteError: pair = ("Der MCP-Server hat die Anfrage abgelehnt.", "The MCP server refused the request.")
        case .checkError: pair = ("Die Verbindung konnte nicht geprüft werden.", "The MCP connection could not be checked.")
        case .removeError: pair = ("Die Verbindung konnte nicht entfernt werden. Öffne diese Ansicht erneut.", "The connection could not be removed. Reopen this view.")
        case .saveError: pair = ("Speichern fehlgeschlagen. Prüfe deine Angaben. Falls die Verbindungen an anderer Stelle geändert wurden, öffne diese Ansicht erneut.", "Could not save. Check your entries. Reopen this view if connections changed elsewhere.")
        }
        return german ? pair.0 : pair.1
    }

    func toolCount(_ count: Int) -> String {
        if german { return count == 1 ? "1 Werkzeug freigegeben" : "\(count) Werkzeuge freigegeben" }
        return count == 1 ? "1 tool enabled" : "\(count) tools enabled"
    }

    func requiredArguments(_ names: [String]) -> String {
        german ? "Immer erforderlich: \(names.joined(separator: ", ")). Prüfe die Verbindung, um dies zu ändern."
               : "Always required: \(names.joined(separator: ", ")). Check the connection to change this."
    }
}
