//
//  IOSMarkdownKeyboardToolbar.swift
//  Textra
//
//  Native UIInputView inputAccessoryView providing fast Markdown & WYSIWYG formatting actions
//  plus inline [[wikilink]] autocomplete chips above the iOS/iPadOS keyboard.
//

#if os(iOS)
import UIKit

/// Action descriptor for `IOSMarkdownKeyboardToolbar`.
@MainActor
public final class IOSMarkdownToolbarActions {
    public var onHeading: (() -> Void)?
    public var onBold: (() -> Void)?
    public var onItalic: (() -> Void)?
    public var onUnderline: (() -> Void)?
    public var onStrikethrough: (() -> Void)?
    public var onCode: (() -> Void)?
    public var onHighlight: (() -> Void)?
    public var onSelectHighlightColor: ((String?) -> Void)?
    public var onChecklist: (() -> Void)?
    public var onBulletList: (() -> Void)?
    public var onWikilink: (() -> Void)?
    public var onMath: (() -> Void)?
    public var onIndent: (() -> Void)?
    public var onOutdent: (() -> Void)?
    public var onUndo: (() -> Void)?
    public var onRedo: (() -> Void)?
    public var onDismissKeyboard: (() -> Void)?

    public init() {}
}

/// Format highlight flags synced from `RichInlineEditorController` or cursor context.
public struct IOSToolbarHighlightState: Equatable {
    public var isBold = false
    public var isItalic = false
    public var isUnderline = false
    public var isStrikethrough = false
    public var isCode = false
    public var isHighlight = false

    public init(
        isBold: Bool = false,
        isItalic: Bool = false,
        isUnderline: Bool = false,
        isStrikethrough: Bool = false,
        isCode: Bool = false,
        isHighlight: Bool = false
    ) {
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderline = isUnderline
        self.isStrikethrough = isStrikethrough
        self.isCode = isCode
        self.isHighlight = isHighlight
    }
}

/// Keyboard accessory toolbar with horizontal formatting controls and live `[[wikilink]]` suggestion pills.
@MainActor
public final class IOSMarkdownKeyboardToolbar: UIInputView {
    private let actions: IOSMarkdownToolbarActions
    private let showsLineStructureActions: Bool

    private let outerStack = UIStackView()
    private let backgroundBlurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let topHairline = UIView()
    private let suggestionScrollView = UIScrollView()
    private let suggestionStack = UIStackView()
    private let formatRow = UIView()
    private let buttonScrollView = UIScrollView()
    private let buttonStack = UIStackView()
    private let buttonEdgeFadeMask = CAGradientLayer()
    private let dismissButton = UIButton(type: .system)
    private let separatorLine = UIView()

    private var boldButton: UIButton?
    private var italicButton: UIButton?
    private var underlineButton: UIButton?
    private var strikeButton: UIButton?
    private var codeButton: UIButton?
    private var highlightButton: UIButton?

    private var outerBottomConstraint: NSLayoutConstraint?
    private var totalHeightConstraint: NSLayoutConstraint?

    private var accentColor: UIColor = .systemIndigo
    private var activeSuggestions: [String] = []
    private var onSelectSuggestion: ((String) -> Void)?

    public override var intrinsicContentSize: CGSize {
        let contentHeight: CGFloat = activeSuggestions.isEmpty ? 44 : 82
        return CGSize(width: UIView.noIntrinsicMetric, height: contentHeight + safeAreaInsets.bottom)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        syncHeightWithSafeArea()
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        syncHeightWithSafeArea()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        buttonEdgeFadeMask.frame = buttonScrollView.bounds
        let width = max(1, buttonScrollView.bounds.width)
        let fadeFraction = NSNumber(value: Double(min(0.08, 14.0 / width)))
        let rightFraction = NSNumber(value: Double(max(0.92, 1.0 - (14.0 / width))))
        buttonEdgeFadeMask.locations = [0, fadeFraction, rightFraction, 1]
    }

    private func syncHeightWithSafeArea() {
        let contentHeight: CGFloat = activeSuggestions.isEmpty ? 44 : 82
        let bottomInset = safeAreaInsets.bottom
        let totalHeight = contentHeight + bottomInset
        outerBottomConstraint?.constant = -bottomInset
        totalHeightConstraint?.constant = totalHeight
        if abs(frame.size.height - totalHeight) > 0.5 {
            frame.size.height = totalHeight
        }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    public init(
        actions: IOSMarkdownToolbarActions,
        showsLineStructureActions: Bool = true,
        accentColor: UIColor = .systemIndigo
    ) {
        self.actions = actions
        self.showsLineStructureActions = showsLineStructureActions
        self.accentColor = accentColor
        super.init(frame: CGRect(x: 0, y: 0, width: 390, height: 44), inputViewStyle: .keyboard)
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.allowsSelfSizing = true
        buildHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func updateAccentColor(_ color: UIColor) {
        accentColor = color
        dismissButton.tintColor = color
    }

    public func updateHighlightState(_ state: IOSToolbarHighlightState) {
        applyButtonHighlight(boldButton, active: state.isBold)
        applyButtonHighlight(italicButton, active: state.isItalic)
        applyButtonHighlight(underlineButton, active: state.isUnderline)
        applyButtonHighlight(strikeButton, active: state.isStrikethrough)
        applyButtonHighlight(codeButton, active: state.isCode)
        applyButtonHighlight(highlightButton, active: state.isHighlight)
    }

    public func setUnderlineVisible(_ visible: Bool) {
        underlineButton?.isHidden = !visible
    }

    public func updateAutocompleteSuggestions(_ titles: [String], onSelect: @escaping (String) -> Void) {
        activeSuggestions = Array(titles.prefix(10))
        onSelectSuggestion = onSelect

        for view in suggestionStack.arrangedSubviews {
            suggestionStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        if activeSuggestions.isEmpty {
            suggestionScrollView.isHidden = true
        } else {
            for title in activeSuggestions {
                var config = UIButton.Configuration.tinted()
                config.title = title
                config.baseForegroundColor = .label
                config.baseBackgroundColor = accentColor.withAlphaComponent(0.18)
                config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
                config.cornerStyle = .capsule
                config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                    var outgoing = incoming
                    outgoing.font = .systemFont(ofSize: 13, weight: .medium)
                    return outgoing
                }
                let pill = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                    self?.onSelectSuggestion?(title)
                })
                suggestionStack.addArrangedSubview(pill)
            }
            suggestionScrollView.isHidden = false
        }

        syncHeightWithSafeArea()
    }

    // MARK: - View Construction

    private func buildHierarchy() {
        backgroundBlurView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backgroundBlurView)
        NSLayoutConstraint.activate([
            backgroundBlurView.topAnchor.constraint(equalTo: topAnchor),
            backgroundBlurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundBlurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundBlurView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        topHairline.backgroundColor = UIColor.separator.withAlphaComponent(0.45)
        topHairline.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topHairline)
        NSLayoutConstraint.activate([
            topHairline.topAnchor.constraint(equalTo: topAnchor),
            topHairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            topHairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            topHairline.heightAnchor.constraint(equalToConstant: 0.5)
        ])

        outerStack.axis = .vertical
        outerStack.spacing = 0
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(outerStack)

        let bottomConstraint = outerStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -safeAreaInsets.bottom)
        self.outerBottomConstraint = bottomConstraint

        let heightConstraint = heightAnchor.constraint(equalToConstant: 44 + safeAreaInsets.bottom)
        heightConstraint.priority = UILayoutPriority(999)
        self.totalHeightConstraint = heightConstraint

        NSLayoutConstraint.activate([
            heightConstraint,
            outerStack.topAnchor.constraint(equalTo: topAnchor),
            outerStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            outerStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomConstraint
        ])

        // Wikilink suggestions row (hidden until user types [[)
        suggestionScrollView.showsHorizontalScrollIndicator = false
        suggestionScrollView.alwaysBounceHorizontal = true
        suggestionScrollView.isHidden = true
        suggestionScrollView.translatesAutoresizingMaskIntoConstraints = false
        suggestionScrollView.heightAnchor.constraint(equalToConstant: 38).isActive = true

        suggestionStack.axis = .horizontal
        suggestionStack.alignment = .center
        suggestionStack.spacing = 6
        suggestionStack.translatesAutoresizingMaskIntoConstraints = false
        suggestionScrollView.addSubview(suggestionStack)

        NSLayoutConstraint.activate([
            suggestionStack.topAnchor.constraint(equalTo: suggestionScrollView.contentLayoutGuide.topAnchor, constant: 4),
            suggestionStack.bottomAnchor.constraint(equalTo: suggestionScrollView.contentLayoutGuide.bottomAnchor, constant: -4),
            suggestionStack.leadingAnchor.constraint(equalTo: suggestionScrollView.contentLayoutGuide.leadingAnchor, constant: 12),
            suggestionStack.trailingAnchor.constraint(equalTo: suggestionScrollView.contentLayoutGuide.trailingAnchor, constant: -12),
            suggestionStack.heightAnchor.constraint(equalTo: suggestionScrollView.frameLayoutGuide.heightAnchor, constant: -8)
        ])

        outerStack.addArrangedSubview(suggestionScrollView)

        // Primary formatting strip
        formatRow.translatesAutoresizingMaskIntoConstraints = false
        formatRow.heightAnchor.constraint(equalToConstant: 44).isActive = true
        outerStack.addArrangedSubview(formatRow)

        buttonScrollView.showsHorizontalScrollIndicator = false
        buttonScrollView.alwaysBounceHorizontal = true
        buttonScrollView.translatesAutoresizingMaskIntoConstraints = false

        buttonEdgeFadeMask.colors = [
            UIColor.clear.cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.clear.cgColor
        ]
        buttonEdgeFadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        buttonEdgeFadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        buttonEdgeFadeMask.locations = [0, 0.04, 0.96, 1]
        buttonScrollView.layer.mask = buttonEdgeFadeMask

        buttonStack.axis = .horizontal
        buttonStack.alignment = .center
        buttonStack.spacing = 4
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonScrollView.addSubview(buttonStack)

        separatorLine.backgroundColor = UIColor.separator.withAlphaComponent(0.5)
        separatorLine.translatesAutoresizingMaskIntoConstraints = false

        var dismissConfig = UIButton.Configuration.plain()
        dismissConfig.image = UIImage(systemName: "keyboard.chevron.compact.down")
        dismissConfig.baseForegroundColor = accentColor
        dismissConfig.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        dismissButton.configuration = dismissConfig
        dismissButton.accessibilityLabel = L10n.tr("ios.keyboard.dismiss")
        dismissButton.imageView?.contentMode = .scaleAspectFit
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.addAction(UIAction { [weak self] _ in
            self?.actions.onDismissKeyboard?()
        }, for: .touchUpInside)

        formatRow.addSubview(buttonScrollView)
        formatRow.addSubview(separatorLine)
        formatRow.addSubview(dismissButton)

        NSLayoutConstraint.activate([
            dismissButton.trailingAnchor.constraint(equalTo: formatRow.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            dismissButton.centerYAnchor.constraint(equalTo: formatRow.centerYAnchor),
            dismissButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
            dismissButton.heightAnchor.constraint(equalToConstant: 34),

            separatorLine.trailingAnchor.constraint(equalTo: dismissButton.leadingAnchor, constant: -4),
            separatorLine.topAnchor.constraint(equalTo: formatRow.topAnchor, constant: 8),
            separatorLine.bottomAnchor.constraint(equalTo: formatRow.bottomAnchor, constant: -8),
            separatorLine.widthAnchor.constraint(equalToConstant: 1),

            buttonScrollView.leadingAnchor.constraint(equalTo: formatRow.safeAreaLayoutGuide.leadingAnchor, constant: 10),
            buttonScrollView.trailingAnchor.constraint(equalTo: separatorLine.leadingAnchor, constant: -2),
            buttonScrollView.topAnchor.constraint(equalTo: formatRow.topAnchor),
            buttonScrollView.bottomAnchor.constraint(equalTo: formatRow.bottomAnchor),

            buttonStack.leadingAnchor.constraint(equalTo: buttonScrollView.contentLayoutGuide.leadingAnchor, constant: 8),
            buttonStack.trailingAnchor.constraint(equalTo: buttonScrollView.contentLayoutGuide.trailingAnchor, constant: -8),
            buttonStack.centerYAnchor.constraint(equalTo: buttonScrollView.frameLayoutGuide.centerYAnchor),
            buttonStack.heightAnchor.constraint(equalToConstant: 36)
        ])

        populateButtons()
        syncHeightWithSafeArea()
    }

    private func populateButtons() {
        if showsLineStructureActions {
            buttonStack.addArrangedSubview(makeToolbarButton(systemName: "number", label: "Heading") { [weak self] in
                self?.actions.onHeading?()
            })
        }

        let bold = makeToolbarButton(systemName: "bold", label: "Bold") { [weak self] in
            self?.actions.onBold?()
        }
        boldButton = bold
        buttonStack.addArrangedSubview(bold)

        let italic = makeToolbarButton(systemName: "italic", label: "Italic") { [weak self] in
            self?.actions.onItalic?()
        }
        italicButton = italic
        buttonStack.addArrangedSubview(italic)

        if actions.onUnderline != nil {
            let underline = makeToolbarButton(systemName: "underline", label: "Underline") { [weak self] in
                self?.actions.onUnderline?()
            }
            underlineButton = underline
            buttonStack.addArrangedSubview(underline)
        }

        let strike = makeToolbarButton(systemName: "strikethrough", label: "Strikethrough") { [weak self] in
            self?.actions.onStrikethrough?()
        }
        strikeButton = strike
        buttonStack.addArrangedSubview(strike)

        let code = makeToolbarButton(systemName: "chevron.left.forwardslash.chevron.right", label: "Inline Code") { [weak self] in
            self?.actions.onCode?()
        }
        codeButton = code
        buttonStack.addArrangedSubview(code)

        if let onSelectHighlightColor = actions.onSelectHighlightColor {
            let hl = makeToolbarButton(systemName: "highlighter", label: "Highlight", action: {})
            hl.showsMenuAsPrimaryAction = true
            hl.menu = makeHighlightColorMenu(onSelect: onSelectHighlightColor)
            highlightButton = hl
            buttonStack.addArrangedSubview(hl)
        } else {
            let hl = makeToolbarButton(systemName: "highlighter", label: "Highlight") { [weak self] in
                self?.actions.onHighlight?()
            }
            highlightButton = hl
            buttonStack.addArrangedSubview(hl)
        }

        if showsLineStructureActions {
            buttonStack.addArrangedSubview(makeToolbarButton(systemName: "checklist", label: "Checklist") { [weak self] in
                self?.actions.onChecklist?()
            })
            buttonStack.addArrangedSubview(makeToolbarButton(systemName: "list.bullet", label: "Bullet List") { [weak self] in
                self?.actions.onBulletList?()
            })
        }

        if actions.onWikilink != nil {
            buttonStack.addArrangedSubview(makeToolbarButton(systemName: "link", label: "Wikilink") { [weak self] in
                self?.actions.onWikilink?()
            })
        }
        if actions.onMath != nil {
            buttonStack.addArrangedSubview(makeToolbarButton(systemName: "function", label: "Math") { [weak self] in
                self?.actions.onMath?()
            })
        }

        if actions.onIndent != nil {
            buttonStack.addArrangedSubview(makeToolbarButton(systemName: "increase.indent", label: "Indent") { [weak self] in
                self?.actions.onIndent?()
            })
        }
        if actions.onOutdent != nil {
            buttonStack.addArrangedSubview(makeToolbarButton(systemName: "decrease.indent", label: "Outdent") { [weak self] in
                self?.actions.onOutdent?()
            })
        }

        buttonStack.addArrangedSubview(makeToolbarButton(systemName: "arrow.uturn.backward", label: "Undo") { [weak self] in
            self?.actions.onUndo?()
        })
        buttonStack.addArrangedSubview(makeToolbarButton(systemName: "arrow.uturn.forward", label: "Redo") { [weak self] in
            self?.actions.onRedo?()
        })
    }

    private func makeHighlightColorMenu(onSelect: @escaping (String?) -> Void) -> UIMenu {
        let removeAction = UIAction(
            title: L10n.tr("wysiwyg.removeHighlight"),
            image: UIImage(systemName: "xmark.circle"),
            attributes: .destructive
        ) { _ in
            onSelect(nil)
        }
        let colorActions = ["yellow", "green", "blue", "pink", "orange", "purple", "red", "teal"].map { color in
            UIAction(title: color.capitalized) { _ in
                onSelect(color)
            }
        }
        let paletteMenu = UIMenu(options: .displayInline, children: colorActions)
        return UIMenu(children: [removeAction, paletteMenu])
    }

    private func makeToolbarButton(
        systemName: String,
        label: String,
        action: @escaping () -> Void
    ) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: systemName, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        config.cornerStyle = .medium
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in
            action()
        })
        button.accessibilityLabel = label
        button.imageView?.contentMode = .scaleAspectFit
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        button.heightAnchor.constraint(equalToConstant: 34).isActive = true
        return button
    }

    private func applyButtonHighlight(_ button: UIButton?, active: Bool) {
        guard let button, var config = button.configuration else { return }
        config.baseForegroundColor = active ? .white : .label
        config.background.backgroundColor = active ? accentColor : .clear
        config.background.cornerRadius = 7
        button.configuration = config
    }
}
#endif
