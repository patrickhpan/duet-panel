import AppKit

/// Menu row: "Dimmed Opacity   60%" above a notched slider (5% steps, 5–100%).
@MainActor
final class OpacitySliderView: NSView {
    static let minPercent = 5
    static let maxPercent = 100
    static let stepPercent = 5

    var onChange: ((Double) -> Void)?

    private let title = NSTextField(labelWithString: "Dimmed Opacity")
    private let valueLabel = NSTextField(labelWithString: "")
    private let slider = NSSlider()

    var isEnabled: Bool = true {
        didSet {
            slider.isEnabled = isEnabled
            let color: NSColor = isEnabled ? .labelColor : .disabledControlTextColor
            title.textColor = color
            valueLabel.textColor = isEnabled ? .secondaryLabelColor : .disabledControlTextColor
        }
    }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 50))

        let font = NSFont.menuFont(ofSize: 0)
        title.font = font
        valueLabel.font = font
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right

        slider.minValue = Double(Self.minPercent)
        slider.maxValue = Double(Self.maxPercent)
        slider.numberOfTickMarks = (Self.maxPercent - Self.minPercent) / Self.stepPercent + 1
        slider.allowsTickMarkValuesOnly = true
        slider.tickMarkPosition = .below
        slider.controlSize = .small
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderMoved)

        for view in [title, valueLabel, slider] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        // 20pt leading inset lines the title up with the other menu items' text.
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            valueLabel.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            valueLabel.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
            slider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            slider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            slider.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            slider.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 0.05 ... 1.0
    var value: Double {
        get { slider.doubleValue / 100 }
        set {
            slider.doubleValue = (newValue * 100 / Double(Self.stepPercent)).rounded() * Double(Self.stepPercent)
            updateLabel()
        }
    }

    @objc private func sliderMoved() {
        updateLabel()
        onChange?(value)
    }

    private func updateLabel() {
        let percent = Int(slider.doubleValue.rounded())
        valueLabel.stringValue = percent >= 100 ? "100% (no dimming)" : "\(percent)%"
    }
}
