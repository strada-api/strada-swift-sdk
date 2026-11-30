import UIKit

/// Shown over the chat when widget-app can't load, so the user can try again or get back to the app.
@MainActor
final class ChatErrorView: UIView {
    var onRetry: (() -> Void)?
    var onClose: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        let title = UILabel()
        title.text = "Couldn't load chat"
        title.font = .preferredFont(forTextStyle: .headline)
        title.adjustsFontForContentSizeCategory = true
        title.textAlignment = .center
        title.numberOfLines = 0

        let message = UILabel()
        message.text = "Check your connection and try again."
        message.font = .preferredFont(forTextStyle: .subheadline)
        message.adjustsFontForContentSizeCategory = true
        message.textColor = .secondaryLabel
        message.textAlignment = .center
        message.numberOfLines = 0

        let retry = UIButton(configuration: .filled(), primaryAction: UIAction(title: "Retry") { [weak self] _ in self?.onRetry?() })
        let close = UIButton(configuration: .plain(), primaryAction: UIAction(title: "Close") { [weak self] _ in self?.onClose?() })

        let stack = UIStackView(arrangedSubviews: [title, message, retry, close])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.setCustomSpacing(24, after: message)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: readableContentGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: readableContentGuide.trailingAnchor),
            // Centered stack items get their natural width, which for a wrapping label is a single character
            title.widthAnchor.constraint(equalTo: stack.widthAnchor),
            message.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}
