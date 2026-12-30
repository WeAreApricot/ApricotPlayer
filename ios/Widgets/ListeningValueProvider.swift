import WidgetKit

struct ListeningValueProvider: ControlValueProvider {
    var previewValue: ListeningState { .example }
    func currentValue() async throws -> ListeningState { .load() }
}
