import AppKit

/// The labels read from the bound model only. Consulting a formatted
/// control's objectValue mid-edit can change the text under the cursor.
@MainActor
final class EstimatePane: NSViewController {
    static let size = NSSize(width: 480, height: 342)
    private let base = NSTextField(string: "")
    private let fee = NSTextField(string: "")
    private let position = NSTextField(labelWithString: "No selection")
    private let amounts = NSTextField(labelWithString: "")
    private let total = NSTextField(labelWithString: "")
    private let pointer = NSTextField(labelWithString: "0")
    private let receipt = NSTextField(labelWithString: "No estimate")
    private let model = EstimateAmounts()
    private let fault: Fault
    private var estimates = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        for (field, name, locale, key, continuous, y) in [
            (base, "Base", "en_US_POSIX", #keyPath(EstimateAmounts.base), fault != .lateBase, 286),
            (fee, "Fee", "de_DE", #keyPath(EstimateAmounts.fee), fault == .earlyFee, 244),
        ] {
            let title = NSTextField(labelWithString: name)
            title.frame = NSRect(x: 24, y: y, width: 94, height: 26)
            root.addSubview(title)
            field.frame = NSRect(x: 124, y: y, width: 332, height: 28)
            field.setAccessibilityLabel(name)
            field.alignment = .left
            let formatter = NumberFormatter()
            formatter.numberStyle = .decimal
            formatter.locale = Locale(identifier: locale)
            formatter.usesGroupingSeparator = fault != .missingGrouping
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
            field.formatter = formatter
            field.bind(.value, to: model, withKeyPath: key, options: [.continuouslyUpdatesValue: continuous])
            root.addSubview(field)
        }
        base.nextKeyView = fee
        fee.nextKeyView = base
        let create = CountedButton(title: "Create estimate", target: self, action: #selector(createEstimate))
        create.counter = pointer
        create.setAccessibilityLabel("Create estimate")
        create.frame = NSRect(x: 20, y: 190, width: 168, height: 36)
        root.addSubview(create)
        for (label, id, y) in [
            (amounts, "amounts", 152), (total, "total", 120),
            (position, "position", 88), (pointer, "pointer", 56), (receipt, "receipt", 24),
        ] {
            label.setAccessibilityIdentifier(id)
            label.frame = NSRect(x: 24, y: y, width: 432, height: 24)
            root.addSubview(label)
        }
        view = root
        updateAmounts()
        model.changed = { [weak self] in self?.updateAmounts() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification,
            object: nil)
    }

    @objc private func selectionChanged(_ notification: Notification) {
        guard let editor = notification.object as? NSTextView,
            editor === base.currentEditor() || editor === fee.currentEditor()
        else { return }
        let range = editor.selectedRange()
        position.stringValue = "\(range.location)+\(range.length)"
    }

    private func updateAmounts() {
        amounts.stringValue = "\(model.baseCents) | \(model.feeCents)"
        if fault != .staleTotal || total.stringValue.isEmpty {
            total.stringValue = "Total \(model.baseCents + model.feeCents)"
        }
    }

    @objc private func createEstimate() {
        estimates += fault == .duplicateEstimate ? 2 : 1
        let price = fault == .wrongBase ? 123450 : model.baseCents
        let extra = fault == .wrongFee ? 1050 : model.feeCents
        receipt.stringValue = "Estimate \(estimates) | \(price) + \(extra) = \(price + extra)"
    }
}

@MainActor
private final class EstimateAmounts: NSObject {
    var changed: (() -> Void)?
    @objc dynamic var base: NSNumber = 1234.50 { didSet { changed?() } }
    @objc dynamic var fee: NSNumber = 10.50 { didSet { changed?() } }

    var baseCents: Int { Int((base.doubleValue * 100).rounded()) }
    var feeCents: Int { Int((fee.doubleValue * 100).rounded()) }
}
