enum RadioDestination: Hashable {
    case stations(RadioList)
    case directory(RadioDirectory, isSurprise: Bool)
    case surprise
    case myStations
    case filters(RadioList?)
}
