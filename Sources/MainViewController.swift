import UIKit
import QuartzCore

final class MainViewController: UIViewController {
    private let streamClient = MJPEGStreamClient()
    private var displayLink: CADisplayLink?

    private var serverBase: String {
        get { UserDefaults.standard.string(forKey: "zoot_server_base") ?? "http://192.168.31.103:8765" }
        set { UserDefaults.standard.set(newValue, forKey: "zoot_server_base") }
    }
    private var scrollSpeed: CGFloat {
        get {
            let v = UserDefaults.standard.double(forKey: "zoot_scroll_speed")
            return v > 0 ? CGFloat(v) : 1.4
        }
        set { UserDefaults.standard.set(Double(newValue), forKey: "zoot_scroll_speed") }
    }

    private let stageView = UIView()
    private let imageLayer = CALayer()
    private var lastFrameSize = CGSize(width: 720, height: 1360)

    private let floatSettingsBtn = UIButton(type: .system)
    private let bottomBar = UIView()
    private var bottomConstraint: NSLayoutConstraint!

    private let quickBar = UIScrollView()
    private var quickBarHeight: NSLayoutConstraint!
    private var quickBarOpen = false

    private let keysToggleBtn = UIButton(type: .system)
    private let textView = UITextView()
    private let sendBtn = UIButton(type: .system)

    // Momentum scroll state
    private var momentumVel: CGFloat = 0
    private var momentumNorm = CGPoint(x: 0.5, y: 0.5)
    private var momentumAccum: CGFloat = 0
    private var panAccum: CGFloat = 0
    private var lastScrollSendTime: CFTimeInterval = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.043, green: 0.055, blue: 0.078, alpha: 1.0)
        setupUI()
        setupGestures()
        setupKeyboardObservers()
        setupDisplayLink()
        NotificationCenter.default.addObserver(self, selector: #selector(onForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        streamClient.connect(baseURLString: serverBase)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = stageView.bounds
        CATransaction.commit()
    }

    private func setupUI() {
        stageView.backgroundColor = .black
        stageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stageView)

        imageLayer.contentsGravity = .resizeAspect
        imageLayer.backgroundColor = UIColor.black.cgColor
        stageView.layer.addSublayer(imageLayer)

        bottomBar.backgroundColor = UIColor(red: 0.063, green: 0.078, blue: 0.11, alpha: 0.98)
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        let topBorder = UIView()
        topBorder.backgroundColor = UIColor(white: 1, alpha: 0.1)
        topBorder.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(topBorder)

        // Quick action bar
        quickBar.showsHorizontalScrollIndicator = false
        quickBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(quickBar)
        let qStack = UIStackView()
        qStack.axis = .horizontal
        qStack.spacing = 6
        qStack.translatesAutoresizingMaskIntoConstraints = false
        quickBar.addSubview(qStack)

        let quickItems: [(String, Selector)] = [
            ("改/删上一楼", #selector(onEditLast)),
            ("同步电脑框", #selector(onPullDraft)),
            ("◀ 上一页", #selector(onSwipeLeft)),
            ("下一页 ▶", #selector(onSwipeRight)),
            ("↻ 重生", #selector(onRegen)),
            ("▶ 继续", #selector(onContinue)),
            ("■ 停止", #selector(onStop)),
            ("退格", #selector(onBackspace)),
            ("清电脑框", #selector(onClearPC)),
            ("滚到底", #selector(onScrollBottom)),
        ]
        for (title, sel) in quickItems {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.setTitleColor(UIColor(white: 0.85, alpha: 1), for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
            b.backgroundColor = UIColor(white: 1, alpha: 0.08)
            b.layer.cornerRadius = 13
            b.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
            b.addTarget(self, action: sel, for: .touchUpInside)
            qStack.addArrangedSubview(b)
        }

        keysToggleBtn.setTitle("⚡", for: .normal)
        keysToggleBtn.setTitleColor(.white, for: .normal)
        keysToggleBtn.backgroundColor = UIColor(white: 1, alpha: 0.08)
        keysToggleBtn.layer.cornerRadius = 18
        keysToggleBtn.translatesAutoresizingMaskIntoConstraints = false
        keysToggleBtn.addTarget(self, action: #selector(toggleQuickBar), for: .touchUpInside)
        bottomBar.addSubview(keysToggleBtn)

        textView.backgroundColor = UIColor(red: 0.10, green: 0.125, blue: 0.17, alpha: 1)
        textView.textColor = .white
        textView.font = .systemFont(ofSize: 16)
        textView.layer.cornerRadius = 18
        textView.layer.borderWidth = 1
        textView.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        textView.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(textView)

        sendBtn.setTitle("发送", for: .normal)
        sendBtn.setTitleColor(.white, for: .normal)
        sendBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        sendBtn.backgroundColor = UIColor(red: 0.055, green: 0.647, blue: 0.914, alpha: 1)
        sendBtn.layer.cornerRadius = 18
        sendBtn.translatesAutoresizingMaskIntoConstraints = false
        sendBtn.addTarget(self, action: #selector(onSend), for: .touchUpInside)
        bottomBar.addSubview(sendBtn)

        // Floating settings pill
        floatSettingsBtn.setTitle("⚙", for: .normal)
        floatSettingsBtn.setTitleColor(.white, for: .normal)
        floatSettingsBtn.titleLabel?.font = .systemFont(ofSize: 16)
        floatSettingsBtn.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.62)
        floatSettingsBtn.layer.cornerRadius = 17
        floatSettingsBtn.layer.borderWidth = 1
        floatSettingsBtn.layer.borderColor = UIColor(white: 1, alpha: 0.22).cgColor
        floatSettingsBtn.translatesAutoresizingMaskIntoConstraints = false
        floatSettingsBtn.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        view.addSubview(floatSettingsBtn)

        bottomConstraint = bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        quickBarHeight = quickBar.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            stageView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stageView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomConstraint,

            topBorder.topAnchor.constraint(equalTo: bottomBar.topAnchor),
            topBorder.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor),
            topBorder.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor),
            topBorder.heightAnchor.constraint(equalToConstant: 0.5),

            quickBar.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 6),
            quickBar.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 8),
            quickBar.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -8),
            quickBarHeight,

            qStack.topAnchor.constraint(equalTo: quickBar.topAnchor),
            qStack.bottomAnchor.constraint(equalTo: quickBar.bottomAnchor),
            qStack.leadingAnchor.constraint(equalTo: quickBar.leadingAnchor),
            qStack.trailingAnchor.constraint(equalTo: quickBar.trailingAnchor),

            keysToggleBtn.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 8),
            keysToggleBtn.topAnchor.constraint(equalTo: quickBar.bottomAnchor, constant: 6),
            keysToggleBtn.widthAnchor.constraint(equalToConstant: 36),
            keysToggleBtn.heightAnchor.constraint(equalToConstant: 36),

            textView.leadingAnchor.constraint(equalTo: keysToggleBtn.trailingAnchor, constant: 6),
            textView.topAnchor.constraint(equalTo: quickBar.bottomAnchor, constant: 6),
            textView.bottomAnchor.constraint(equalTo: bottomBar.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            textView.heightAnchor.constraint(equalToConstant: 38),

            sendBtn.leadingAnchor.constraint(equalTo: textView.trailingAnchor, constant: 6),
            sendBtn.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -8),
            sendBtn.centerYAnchor.constraint(equalTo: textView.centerYAnchor),
            sendBtn.widthAnchor.constraint(equalToConstant: 58),
            sendBtn.heightAnchor.constraint(equalToConstant: 36),

            floatSettingsBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 46),
            floatSettingsBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            floatSettingsBtn.widthAnchor.constraint(equalToConstant: 34),
            floatSettingsBtn.heightAnchor.constraint(equalToConstant: 34),
        ])
    }

    private func setupDisplayLink() {
        let link = CADisplayLink(target: self, selector: #selector(onTick(_:)))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func onTick(_ link: CADisplayLink) {
        if let cg = streamClient.popLatestCGImage() {
            lastFrameSize = CGSize(width: cg.width, height: cg.height)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            imageLayer.contents = cg
            CATransaction.commit()
        }

        // 120Hz smooth momentum scrolling
        if abs(momentumVel) > 0.03 {
            let dt = CGFloat(min(0.032, max(0.004, link.targetTimestamp - link.timestamp)))
            momentumAccum += momentumVel * dt * 1000.0 * scrollSpeed
            let now = CACurrentMediaTime()
            if abs(momentumAccum) >= 12 && (now - lastScrollSendTime) >= 0.012 {
                let delta = Int(momentumAccum.rounded())
                momentumAccum = 0
                lastScrollSendTime = now
                postAPI("/api/scroll", body: ["nx": momentumNorm.x, "ny": momentumNorm.y, "delta": delta])
            }
            momentumVel *= pow(0.92, dt * 60.0)
        } else {
            momentumVel = 0
        }
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        stageView.addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        stageView.addGestureRecognizer(pan)
    }

    private func normPoint(inStage pt: CGPoint) -> CGPoint? {
        let bounds = stageView.bounds
        guard bounds.width > 0, bounds.height > 0, lastFrameSize.width > 0, lastFrameSize.height > 0 else { return nil }
        let scale = min(bounds.width / lastFrameSize.width, bounds.height / lastFrameSize.height)
        let drawW = lastFrameSize.width * scale
        let drawH = lastFrameSize.height * scale
        let offsetX = (bounds.width - drawW) * 0.5
        let offsetY = (bounds.height - drawH) * 0.5
        let nx = (pt.x - offsetX) / drawW
        let ny = (pt.y - offsetY) / drawH
        guard nx >= 0, nx <= 1, ny >= 0, ny <= 1 else { return nil }
        return CGPoint(x: nx, y: ny)
    }

    @objc private func handleTap(_ gr: UITapGestureRecognizer) {
        momentumVel = 0
        view.endEditing(true)
        let pt = gr.location(in: stageView)
        guard let norm = normPoint(inStage: pt) else { return }
        postAPI("/api/click", body: ["nx": norm.x, "ny": norm.y])
    }

    @objc private func handlePan(_ gr: UIPanGestureRecognizer) {
        let pt = gr.location(in: stageView)
        let norm = normPoint(inStage: pt) ?? CGPoint(x: 0.5, y: 0.5)
        switch gr.state {
        case .began:
            momentumVel = 0
            panAccum = 0
        case .changed:
            let trans = gr.translation(in: stageView)
            gr.setTranslation(.zero, in: stageView)
            panAccum += trans.y * scrollSpeed
            let now = CACurrentMediaTime()
            if abs(panAccum) >= 8 && (now - lastScrollSendTime) >= 0.012 {
                let delta = Int(panAccum.rounded())
                panAccum = 0
                lastScrollSendTime = now
                postAPI("/api/scroll", body: ["nx": norm.x, "ny": norm.y, "delta": delta])
            }
        case .ended:
            if abs(panAccum) >= 4 {
                postAPI("/api/scroll", body: ["nx": norm.x, "ny": norm.y, "delta": Int(panAccum.rounded())])
                panAccum = 0
            }
            let vy = gr.velocity(in: stageView).y / 1000.0
            if abs(vy) > 0.18 {
                momentumNorm = norm
                momentumVel = max(-3.2, min(3.2, vy))
            }
        default:
            break
        }
    }

    private func setupKeyboardObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onKeyboardChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    @objc private func onKeyboardChange(_ note: Notification) {
        guard let info = note.userInfo,
              let endFrame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval else { return }
        let kbHeight = max(0, view.bounds.height - endFrame.origin.y)
        bottomConstraint.constant = -kbHeight
        UIView.animate(withDuration: duration) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func onForeground() {
        streamClient.connect(baseURLString: serverBase)
    }

    @objc private func toggleQuickBar() {
        quickBarOpen.toggle()
        quickBarHeight.constant = quickBarOpen ? 32 : 0
        UIView.animate(withDuration: 0.18) { self.view.layoutIfNeeded() }
    }

    @objc private func onSend() {
        let txt = textView.text ?? ""
        guard !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        textView.text = ""
        postAPI("/api/text", body: ["text": txt, "auto_focus": true, "press_enter": true])
    }

    @objc private func onPullDraft() {
        getAPI("/api/bridge/state") { [weak self] json in
            guard let self = self, let connected = json["connected"] as? Bool, connected else { return }
            let draft = json["draft"] as? String ?? ""
            DispatchQueue.main.async {
                self.textView.text = draft
                self.textView.becomeFirstResponder()
            }
        }
    }

    @objc private func onEditLast() {
        getAPI("/api/bridge/state") { [weak self] json in
            guard let self = self,
                  let connected = json["connected"] as? Bool, connected,
                  let lastMes = json["last_mes"] as? [String: Any],
                  let text = lastMes["mes"] as? String else { return }
            let name = lastMes["name"] as? String ?? "上一楼"
            DispatchQueue.main.async {
                let alert = UIAlertController(title: "编辑：\(name)", message: "\n\n\n\n\n\n\n\n", preferredStyle: .alert)
                let tv = UITextView(frame: CGRect(x: 12, y: 52, width: 246, height: 150))
                tv.text = text
                tv.font = .systemFont(ofSize: 14)
                tv.layer.cornerRadius = 8
                tv.backgroundColor = UIColor.secondarySystemBackground
                alert.view.addSubview(tv)
                alert.addAction(UIAlertAction(title: "取消", style: .cancel))
                alert.addAction(UIAlertAction(title: "保存回电脑", style: .default) { _ in
                    self.postAPI("/api/bridge/cmd", body: ["type": "edit_last_mes", "text": tv.text ?? ""])
                })
                self.present(alert, animated: true)
            }
        }
    }

    @objc private func onSwipeLeft() { postAPI("/api/bridge/cmd", body: ["type": "swipe_left"]) }
    @objc private func onSwipeRight() { postAPI("/api/bridge/cmd", body: ["type": "swipe_right"]) }
    @objc private func onRegen() { postAPI("/api/bridge/cmd", body: ["type": "regen"]) }
    @objc private func onContinue() { postAPI("/api/bridge/cmd", body: ["type": "continue"]) }
    @objc private func onStop() { postAPI("/api/bridge/cmd", body: ["type": "stop"]) }
    @objc private func onBackspace() { postAPI("/api/key", body: ["key": "backspace"]) }
    @objc private func onClearPC() { postAPI("/api/key", body: ["key": "clear_all"]) }
    @objc private func onScrollBottom() { postAPI("/api/scroll", body: ["nx": 0.5, "ny": 0.5, "delta": -2400]) }

    @objc private func openSettings() {
        let sheet = UIAlertController(title: "ZOOT 投屏设置 (120Hz)", message: "当前地址：\(serverBase)", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "切换电脑窗口（酒馆1 / 2）", style: .default) { _ in
            self.openWindowPicker()
        })
        sheet.addAction(UIAlertAction(title: "模式：防 HDR 过曝（窗口直采）", style: .default) { _ in
            self.postAPI("/api/config", body: ["mode": "window"])
        })
        sheet.addAction(UIAlertAction(title: "模式：120Hz 极速（DXGI）", style: .default) { _ in
            self.postAPI("/api/config", body: ["mode": "screen", "target_fps": 120])
        })
        sheet.addAction(UIAlertAction(title: "画质：原画最高清 (Q92 · 无缩放)", style: .default) { _ in
            self.postAPI("/api/config", body: ["quality": 92, "full_res": true])
        })
        sheet.addAction(UIAlertAction(title: "画质：极速低延迟 (Q76 · 120Hz)", style: .default) { _ in
            self.postAPI("/api/config", body: ["quality": 76, "full_res": false])
        })
        sheet.addAction(UIAlertAction(title: "帧率：120 FPS (DXGI)", style: .default) { _ in
            self.postAPI("/api/config", body: ["target_fps": 120])
        })
        sheet.addAction(UIAlertAction(title: "帧率：60 FPS", style: .default) { _ in
            self.postAPI("/api/config", body: ["target_fps": 60])
        })
        sheet.addAction(UIAlertAction(title: "修改电脑 IP 地址", style: .default) { _ in
            let ipAlert = UIAlertController(title: "电脑端投屏地址", message: nil, preferredStyle: .alert)
            ipAlert.addTextField { tf in tf.text = self.serverBase }
            ipAlert.addAction(UIAlertAction(title: "取消", style: .cancel))
            ipAlert.addAction(UIAlertAction(title: "保存并连接", style: .default) { _ in
                if let val = ipAlert.textFields?.first?.text, !val.isEmpty {
                    self.serverBase = val
                    self.streamClient.connect(baseURLString: val)
                }
            })
            self.present(ipAlert, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "重连画面", style: .default) { _ in
            self.streamClient.connect(baseURLString: self.serverBase)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = floatSettingsBtn
            pop.sourceRect = floatSettingsBtn.bounds
        }
        present(sheet, animated: true)
    }

    private func openWindowPicker() {
        getAPI("/api/windows") { [weak self] obj in
            guard let self = self,
                  let wins = obj["windows"] as? [[String: Any]] else { return }
            let curHwnd = (obj["current"] as? [String: Any])?["hwnd"] as? Int ?? 0
            DispatchQueue.main.async {
                let picker = UIAlertController(title: "选择投屏窗口", message: "开多个酒馆窗口可在此自由切换", preferredStyle: .actionSheet)
                for (idx, w) in wins.prefix(12).enumerated() {
                    let hwnd = w["hwnd"] as? Int ?? 0
                    let title = (w["title"] as? String ?? "窗口").prefix(28)
                    let mark = (hwnd == curHwnd) ? "✓ " : ""
                    let label = "\(mark)[\(idx + 1)] \(title)"
                    picker.addAction(UIAlertAction(title: label, style: .default) { _ in
                        self.postAPI("/api/select", body: ["hwnd": hwnd])
                    })
                }
                picker.addAction(UIAlertAction(title: "取消", style: .cancel))
                if let pop = picker.popoverPresentationController {
                    pop.sourceView = self.floatSettingsBtn
                    pop.sourceRect = self.floatSettingsBtn.bounds
                }
                self.present(picker, animated: true)
            }
        }
    }

    private func postAPI(_ path: String, body: [String: Any]) {
        guard let url = URL(string: "\(serverBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")))\(path)"),
              let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        URLSession.shared.dataTask(with: req).resume()
    }

    private func getAPI(_ path: String, completion: @escaping ([String: Any]) -> Void) {
        guard let url = URL(string: "\(serverBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")))\(path)") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            completion(obj)
        }.resume()
    }
}
