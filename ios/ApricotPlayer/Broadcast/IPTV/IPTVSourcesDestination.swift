enum IPTVSourcesDestination: Hashable {
    case open(IPTVSource)
    case edit(IPTVSource)
    case saved(SavedChannels)
}
