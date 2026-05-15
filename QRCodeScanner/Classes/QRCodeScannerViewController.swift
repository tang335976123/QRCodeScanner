//
//  QRCodeScannerViewController.swift
//  TlUIKit
//
//  Created by tangjilin on 2026/5/12.
//
//  【二维码/条形码扫描控制器】
//
//  功能概览：
//    1. 相机权限检查与引导（授权 / 未决定 / 拒绝 三种状态处理）
//    2. 基于 AVFoundation 的实时条码识别（支持 11 种格式）
//    3. 扫描框 UI：四角标识 + 扫描线动画（CABasicAnimation）
//    4. 手电筒开关（AVCaptureDevice.torchMode 控制）
//    5. 相册图片识别（PHPickerViewController + CIDetector）
//    6. 震动反馈（AudioServicesPlaySystemSound）
//    7. 委托模式回调结果（成功 / 取消 / 失败）
//
//  使用方式（调用方）：
//    let vc = QRCodeScannerViewController()
//    vc.delegate = self
//    vc.autoDismiss = true
//    vc.supportContinuousScan = false
//    vc.modalPresentationStyle = .fullScreen
//    present(vc, animated: true)
//
//  依赖框架：
//    - AVFoundation : 相机采集、条码元数据解析
//    - PhotosUI     : 相册图片选择器（PHPickerViewController，iOS 14+）
//    - AudioToolbox : 震动反馈（通过 SystemSoundID）
//

import UIKit
import AVFoundation  // 相机采集与条码识别
import PhotosUI      // 相册访问（iOS 14+，无需申请相册权限）

// MARK: - 委托协议

/// 扫码结果回调协议
/// @objc 标注使协议可在 Objective-C 中作为 delegate 类型使用
/// 使用 weak 修饰委托属性，避免循环引用
@objc public protocol QRCodeScannerDelegate: AnyObject {

    /// 扫码成功，返回识别到的字符串内容
    /// - Parameters:
    ///   - scanner: 当前扫码控制器
    ///   - result: 条码内容（如：URL 字符串、纯文本、JSON 等）
    func qrScanner(_ scanner: QRCodeScannerViewController,
                   didScan result: String)

    /// 用户主动取消扫码（点击关闭按钮，或相机权限拒绝后选择取消）
    /// - Parameter scanner: 当前扫码控制器
    func qrScannerDidCancel(_ scanner: QRCodeScannerViewController)

    /// 扫码过程中发生错误（如：摄像头初始化失败）
    /// - Parameters:
    ///   - scanner: 当前扫码控制器
    ///   - error: 错误详情
    func qrScanner(_ scanner: QRCodeScannerViewController,
                   didFail error: Error)
}

// MARK: - 主类

/// 二维码/条形码扫描控制器（公开类，支持跨模块使用）
///
/// @objcMembers 将所有 public 成员自动桥接到 Objective-C，
/// 使 OC 代码可以直接访问属性和方法，无需逐一添加 @objc
@objcMembers
public class QRCodeScannerViewController: UIViewController {

    // MARK: - Public 配置属性

    /// 扫码结果委托，必须设置才能接收回调（weak 避免循环引用）
    public weak var delegate: QRCodeScannerDelegate?

    /// 扫码成功后是否自动 dismiss 当前控制器，默认 true
    /// 设为 false 时，调用方需自行 dismiss
    public var autoDismiss = true

    /// 是否启用连续扫码模式，默认 false（单次扫码后停止）
    /// 设为 true 时，扫到结果后继续识别，适用于批量扫码场景
    public var supportContinuousScan = false

    /// 是否启用扫描线动画，默认 true
    public var enableScanAnimation = true

    /// 扫描线颜色，默认系统绿色
    public var scanLineColor: UIColor = .systemGreen

    /// 扫描线往返一次的动画时长（秒），默认 2.0s
    public var scanAnimationDuration: TimeInterval = 2.0

    /// 扫描线的高度（pt），默认 2pt（细线风格）
    /// 可按需调大，如设为 12 呈现光带效果
    /// - Note: 必须在 present 前设置，viewDidLoad 之后修改无效
    public var scanLineHeight: CGFloat = 2

    // MARK: - Private 内部属性

    /// AVFoundation 媒体采集会话，管理输入（相机）和输出（元数据）的连接
    private let session = AVCaptureSession()

    /// 相机实时预览层，渲染到 view.layer 的最底层（index 0）
    private var previewLayer: AVCaptureVideoPreviewLayer!

    /// 标记扫码引擎是否处于就绪/运行状态，用于 viewWillAppear 中恢复会话
    private var isReading = false

    /// 扫码框容器视图，用于承载四角标识和扫描线
    private let scanFrameView = UIView()

    /// 扫描线图片视图，通过 CABasicAnimation 实现上下移动动画
    private let scanLine = UIImageView()

    /// 手电筒当前状态（true = 开启）
    private var isTorchOn = false

    /// 专用后台队列：startRunning/stopRunning 是阻塞调用，放主线程会卡 UI
    private let sessionQueue = DispatchQueue(label: "com.tluikit.scanner.session")

    /// 支持识别的条码类型列表
    /// 涵盖：二维码、EAN 系列、PDF417、Code 系列、UPC、Aztec、DataMatrix、ITF-14
    private let supportedTypes: [AVMetadataObject.ObjectType] = [
        .qr,        // 二维码（最常用）
        .ean8,      // EAN-8 商品条形码（8位）
        .ean13,     // EAN-13 商品条形码（13位，超市最常见）
        .pdf417,    // PDF417 二维条形码（常见于身份证、快递单）
        .code128,   // Code 128 线性条形码（工业常用）
        .code39,    // Code 39 线性条形码（医疗、汽车行业）
        .code93,    // Code 93 线性条形码（Code 39 增强版）
        .upce,      // UPC-E 简化商品条形码（北美）
        .aztec,     // Aztec 二维码（航空登机牌常用）
        .dataMatrix,// DataMatrix 二维码（电子元器件标识）
        .itf14      // ITF-14 物流条形码（外包装箱）
    ]

    // MARK: - 生命周期

    /// 视图加载完成：初始化背景色、UI 布局、相机权限检查
    public override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .black  // 相机预览层挂载前先显示黑色背景
        setupUI()                       // 构建扫码框、按钮等 UI 元素
        checkCameraPermission()         // 检查并请求相机权限，通过后启动扫码引擎
    }

    /// 视图即将显示：若扫码引擎已就绪但会话已停止（如从后台返回），则恢复会话
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        // isReading 为 true 说明 setupScanner 已成功执行过，此时可安全恢复会话
        // startRunning 是阻塞调用，必须在 sessionQueue（后台线程）执行
        if !session.isRunning && isReading {
            sessionQueue.async { [weak self] in
                self?.session.startRunning()
            }
        }
    }

    /// 视图即将消失：停止采集会话，释放相机资源，避免后台占用
    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)

        // stopRunning 同样是阻塞调用，放后台避免 dismiss 动画卡顿
        if session.isRunning {
            sessionQueue.async { [weak self] in
                self?.session.stopRunning()
            }
        }
    }

    /// 视图布局更新完成：更新预览层尺寸，并在首次布局时启动扫描线动画
    /// - Note: viewDidLayoutSubviews 可能被多次调用（旋转、键盘弹出等），
    ///         通过检查 animation(forKey:) 避免重复添加动画
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        // 将预览层尺寸同步到最新 view.bounds（支持横竖屏切换）
        previewLayer?.frame = view.bounds

        // 仅在动画未运行时才启动（防止重复添加导致动画闪烁）
        if enableScanAnimation,
           scanLine.layer.animation(forKey: "scanLineAnimation") == nil {
            startScanAnimation()
        }
    }
}

// MARK: - 相机权限管理

private extension QRCodeScannerViewController {

    /// 检查相机授权状态，根据状态决定是启动扫码还是提示用户授权
    func checkCameraPermission() {

        switch AVCaptureDevice.authorizationStatus(for: .video) {

        case .authorized:
            // 已授权：直接初始化扫码引擎
            setupScanner()

        case .notDetermined:
            // 首次询问：弹出系统权限对话框，根据用户选择执行对应逻辑
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    // 权限回调在子线程，切回主线程更新 UI
                    granted ? self?.setupScanner() : self?.showCameraDeniedAlert()
                }
            }

        default:
            // .denied 或 .restricted：权限已被拒绝，引导用户前往设置
            showCameraDeniedAlert()
        }
    }

    /// 弹出相机权限拒绝提示框
    /// 提供「取消」和「前往设置」两个选项
    func showCameraDeniedAlert() {

        let alert = UIAlertController(
            title: "无法访问相机",
            message: "请前往设置开启相机权限",
            preferredStyle: .alert
        )

        // 取消：回调 delegate 的取消方法，让调用方决定后续处理
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
            guard let self else { return }
            self.delegate?.qrScannerDidCancel(self)
        })

        // 前往设置：跳转到系统设置的应用权限页
        alert.addAction(UIAlertAction(title: "设置", style: .default) { _ in
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        })

        present(alert, animated: true)
    }
}

// MARK: - 扫码引擎初始化

private extension QRCodeScannerViewController {

    /// 配置并启动 AVFoundation 扫码引擎
    ///
    /// 执行步骤：
    ///   1. 【sessionQueue】设置分辨率 preset（720p）+ 连续自动对焦/曝光 + 创建输入输出
    ///   2. 【sessionQueue】startRunning（阻塞调用，不能放主线程）
    ///   3. 【主线程】挂载预览层和遮罩层（UI 操作必须在主线程）
    func setupScanner() {

        sessionQueue.async { [weak self] in
            guard let self else { return }

            do {
                guard let device = AVCaptureDevice.default(for: .video) else {
                    throw NSError(domain: "QRCodeScanner",
                                  code: -1,
                                  userInfo: [NSLocalizedDescriptionKey: "摄像头不可用"])
                }

                // ── 优化1：分辨率 preset ──────────────────────────────────────
                // 默认 .high 在 iPhone 14 Pro 以上是 4K，逐帧处理数据量极大。
                // .hd1280x720 对所有条码识别已完全够用，帧处理速度提升明显。
                if self.session.canSetSessionPreset(.hd1280x720) {
                    self.session.sessionPreset = .hd1280x720
                }

                // ── 优化2：连续自动对焦 + 自动曝光 ───────────────────────────
                // continuousAutoFocus：相机持续追焦，对准二维码后毫秒级锁定。
                // continuousAutoExposure：自动适应光线变化，暗光下也能快速识别。
                // 注意：lockForConfiguration 需在添加 input 之前调用，避免与会话配置竞争。
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()

                let input = try AVCaptureDeviceInput(device: device)
                if self.session.canAddInput(input) {
                    self.session.addInput(input)
                }

                let output = AVCaptureMetadataOutput()
                if self.session.canAddOutput(output) {
                    self.session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: .main)
                    output.metadataObjectTypes = self.supportedTypes
                }

                // startRunning 是阻塞调用（可能耗时 100-300ms），必须在后台线程执行
                self.session.startRunning()
                self.isReading = true

                // 预览层和遮罩是 UI 操作，切回主线程执行
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.previewLayer = AVCaptureVideoPreviewLayer(session: self.session)
                    self.previewLayer.videoGravity = .resizeAspectFill
                    self.previewLayer.frame = self.view.bounds
                    self.view.layer.insertSublayer(self.previewLayer, at: 0)
                    self.addMaskLayer()
                    self.view.bringSubviewToFront(self.scanFrameView)
                }

            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.delegate?.qrScanner(self, didFail: error)
                }
            }
        }
    }
}

// MARK: - UI 构建

private extension QRCodeScannerViewController {

    /// 构建扫码页面 UI（扫码框、提示文字、按钮等）
    /// 使用 frame 布局（非 AutoLayout），因部分元素依赖 view.bounds，时机更安全
    func setupUI() {

        let size: CGFloat = 260  // 扫码框边长

        // 计算扫码框的位置：水平居中，垂直位于屏幕 22% 处
        scanFrameView.frame = CGRect(
            x: (view.bounds.width - size) / 2,
            y: view.bounds.height * 0.22,
            width: size,
            height: size
        )

        scanFrameView.backgroundColor = .clear  // 背景透明，仅四角标识可见
        view.addSubview(scanFrameView)

        addCornerLayer()   // 绘制四个角落标识
        addScanLine()      // 添加扫描动画线
        addTipLabel()      // 添加底部提示文字
        addCloseButton()   // 添加关闭按钮（左上角）
        addTorchButton()   // 添加手电筒按钮
        addAlbumButton()   // 添加相册识别按钮
    }

    /// 在预览层与 UI 之间插入半透明暗色遮罩层
    ///
    /// 原理：使用 UIBezierPath 的 evenOdd 填充规则，
    /// 将全屏路径和扫码框路径叠加，使扫码框区域"镂空"（透明），其余区域呈暗色
    func addMaskLayer() {

        // 外层路径：整个屏幕
        let path = UIBezierPath(rect: view.bounds)

        // 内层路径：扫码框区域（将被镂空）
        let transparentPath = UIBezierPath(rect: scanFrameView.frame)
        path.append(transparentPath)

        let maskLayer = CAShapeLayer()
        maskLayer.path = path.cgPath
        maskLayer.fillRule = .evenOdd  // 偶奇规则：两路径重叠区域透明
        maskLayer.fillColor = UIColor.black.withAlphaComponent(0.55).cgColor  // 55% 透明黑

        // 插在预览层之上，扫码框 UI 之下
        view.layer.insertSublayer(maskLayer, above: previewLayer)
    }

    /// 绘制扫码框四个角落的标识线（L 形）
    ///
    /// 每个角由两条 24pt 长的绿色线段组成，通过 CAShapeLayer 绘制
    /// 四个角的坐标以 scanFrameView 的 bounds 为参考系
    func addCornerLayer() {

        let cornerLength: CGFloat = 24   // 每段角线的长度
        let lineWidth: CGFloat = 4       // 线条宽度
        let color = UIColor.systemGreen.cgColor

        // 每个元组代表一个角的三个关键点：(起点, 角顶点, 终点)
        // 绘制顺序：左上角 → 右上角 → 左下角 → 右下角
        let corners: [(CGPoint, CGPoint, CGPoint)] = [

            // 左上角
            (CGPoint(x: 0, y: cornerLength),
             CGPoint.zero,
             CGPoint(x: cornerLength, y: 0)),

            // 右上角
            (CGPoint(x: scanFrameView.bounds.width - cornerLength, y: 0),
             CGPoint(x: scanFrameView.bounds.width, y: 0),
             CGPoint(x: scanFrameView.bounds.width, y: cornerLength)),

            // 左下角
            (CGPoint(x: 0, y: scanFrameView.bounds.height - cornerLength),
             CGPoint(x: 0, y: scanFrameView.bounds.height),
             CGPoint(x: cornerLength, y: scanFrameView.bounds.height)),

            // 右下角
            (CGPoint(x: scanFrameView.bounds.width - cornerLength,
                     y: scanFrameView.bounds.height),
             CGPoint(x: scanFrameView.bounds.width,
                     y: scanFrameView.bounds.height),
             CGPoint(x: scanFrameView.bounds.width,
                     y: scanFrameView.bounds.height - cornerLength))
        ]

        corners.forEach {

            // 用 UIBezierPath 绘制 L 形路径
            let path = UIBezierPath()
            path.move(to: $0.0)     // 移动到起点
            path.addLine(to: $0.1)  // 画线到角顶点
            path.addLine(to: $0.2)  // 画线到终点

            let layer = CAShapeLayer()
            layer.path = path.cgPath
            layer.strokeColor = color
            layer.lineWidth = lineWidth
            layer.fillColor = UIColor.clear.cgColor  // 不填充，仅描边

            scanFrameView.layer.addSublayer(layer)
        }
    }

    /// 添加扫描线视图并启动动画
    ///
    /// 扫描线使用渐变图片（两端透明，中间不透明），高度由 scanLineHeight 控制，宽度等于扫码框
    /// 延迟 0.1s 启动动画，等待 view 完成布局后确保 bounds 正确
    func addScanLine() {

        scanLine.frame = CGRect(
            x: 0,
            y: 0,
            width: scanFrameView.bounds.width,
            height: scanLineHeight  // 由外部 scanLineHeight 属性控制
        )

        // 使用 Core Graphics 绘制水平渐变图（左右两端透明，中间显色）
        scanLine.image = createScanLineImage(
            size: scanLine.bounds.size,
            color: scanLineColor
        )

        scanFrameView.addSubview(scanLine)

        guard enableScanAnimation else { return }

        // 延迟 0.1s 启动，确保 scanFrameView.bounds 已完成布局计算
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.startScanAnimation()
        }
    }

    // ⭐⭐⭐ 核心修复：扫码动画（稳定版）
    // 使用 CABasicAnimation 代替 UIView.animate，避免与 Auto Layout 冲突
    // autoreverses = true 实现上→下→上的往返循环，无需手动处理反向

    /// 启动（或重启）扫描线往返移动动画（上→下→上，无限循环）
    ///
    /// 动画原理：通过 transform.translation.y 从 0 移动到扫码框底部，
    /// autoreverses = true 让动画自动反向播放，形成来回扫描效果
    func startScanAnimation() {

        // 先移除旧动画，防止多次调用叠加
        scanLine.layer.removeAllAnimations()

        // 可移动的最大距离 = 扫码框高度 - 扫描线自身高度
        let distance = scanFrameView.bounds.height - scanLine.bounds.height

        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = 0           // 从扫码框顶部出发
        animation.toValue = distance      // 移动到扫码框底部
        animation.duration = scanAnimationDuration
        animation.autoreverses = true     // 到达底部后自动反向（下→上），实现来回扫描
        animation.repeatCount = .infinity // 无限循环
        animation.timingFunction = CAMediaTimingFunction(name: .linear)  // 匀速移动
        animation.isRemovedOnCompletion = false  // 动画结束后不自动移除

        scanLine.layer.add(animation, forKey: "scanLineAnimation")
    }

    /// 生成扫描线渐变图片
    ///
    /// 渐变方向：水平（从左到右）
    /// 渐变色：透明(0%) → 指定颜色(95%) → 透明(0%)，形成两端淡出效果
    /// - Parameters:
    ///   - size: 图片尺寸（等于扫描线的 bounds.size）
    ///   - color: 扫描线的主色调
    /// - Returns: 渐变图片，失败时返回 nil
    func createScanLineImage(size: CGSize, color: UIColor) -> UIImage? {

        let renderer = UIGraphicsImageRenderer(size: size)

        return renderer.image { ctx in

            // 定义三个色点：两端透明，中心不透明
            let colors = [
                color.withAlphaComponent(0).cgColor,     // 左端：完全透明
                color.withAlphaComponent(0.95).cgColor,  // 中心：接近不透明
                color.withAlphaComponent(0).cgColor      // 右端：完全透明
            ]

            let locations: [CGFloat] = [0, 0.5, 1]  // 对应三个色点在 0-1 范围内的位置

            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors as CFArray,
                locations: locations
            ) else { return }

            // 水平方向绘制线性渐变（Y 轴固定在图片高度的一半）
            ctx.cgContext.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: size.height / 2),          // 从左边缘出发
                end: CGPoint(x: size.width, y: size.height / 2),    // 到右边缘结束
                options: []
            )
        }
    }

    /// 添加扫码框下方的提示文字标签
    func addTipLabel() {

        let label = UILabel()
        label.text = "请将二维码/条码放入框内"
        label.textColor = .white
        label.font = .systemFont(ofSize: 15)
        label.textAlignment = .center

        // 位于扫码框正下方 20pt 处，左右各留 20pt 边距
        label.frame = CGRect(
            x: 20,
            y: scanFrameView.frame.maxY + 20,
            width: view.bounds.width - 40,
            height: 30
        )

        view.addSubview(label)
    }

    /// 添加关闭按钮（左上角固定位置）
    /// 点击后触发 closeAction，通知 delegate 并 dismiss 当前控制器
    func addCloseButton() {

        let button = UIButton(type: .system)
        button.setTitle("关闭", for: .normal)
        button.tintColor = .white
        button.frame = CGRect(x: 20, y: 55, width: 60, height: 40)  // 距左 20，距顶 55（避开状态栏）

        button.addTarget(self,
                          action: #selector(closeAction),
                          for: .touchUpInside)

        view.addSubview(button)
    }

    /// 添加手电筒开关按钮（扫码框下方左侧）
    /// 点击后调用 toggleTorch，切换 AVCaptureDevice 的 torchMode
    func addTorchButton() {

        let button = UIButton(type: .system)
        button.setTitle("手电筒", for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.white.withAlphaComponent(0.15)  // 半透明背景
        button.layer.cornerRadius = 22  // 圆角（高度 44 / 2）

        // 位于扫码框下方 80pt，水平向左偏移 110pt（与相册按钮对称分布）
        button.frame = CGRect(
            x: view.bounds.width / 2 - 110,
            y: scanFrameView.frame.maxY + 80,
            width: 90,
            height: 44
        )

        button.addTarget(self,
                          action: #selector(toggleTorch),
                          for: .touchUpInside)

        view.addSubview(button)
    }

    /// 添加相册识别按钮（扫码框下方右侧）
    /// 点击后打开 PHPickerViewController，识别选中图片中的二维码
    func addAlbumButton() {

        let button = UIButton(type: .system)
        button.setTitle("相册识别", for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        button.layer.cornerRadius = 22

        // 位于扫码框下方 80pt，水平向右偏移 20pt
        button.frame = CGRect(
            x: view.bounds.width / 2 + 20,
            y: scanFrameView.frame.maxY + 80,
            width: 90,
            height: 44
        )

        button.addTarget(self,
                          action: #selector(openAlbum),
                          for: .touchUpInside)

        view.addSubview(button)
    }
}

// MARK: - 按钮事件处理

private extension QRCodeScannerViewController {

    /// 关闭按钮点击事件
    /// 先通知代理用户已取消，再动画关闭当前控制器
    @objc func closeAction() {
        delegate?.qrScannerDidCancel(self)
        dismiss(animated: true)
    }

    /// 手电筒切换事件
    ///
    /// 实现步骤：
    ///   1. 获取视频设备并检查是否支持手电筒
    ///   2. 锁定设备配置（线程安全）
    ///   3. 切换 torchMode（.off / .on(level: 1.0)）
    ///   4. 更新 isTorchOn 状态
    ///   5. 解锁设备配置
    @objc func toggleTorch() {

        guard let device = AVCaptureDevice.default(for: .video),
              device.hasTorch,
              session.isRunning  // 手电筒依赖 session 运行，未启动时不操作
        else { return }

        // 在 sessionQueue 执行，与 setupScanner 的 lockForConfiguration 串行化，
        // 避免两处同时 lock 同一设备导致 catch 无效吞掉错误
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                try device.lockForConfiguration()
                if self.isTorchOn {
                    device.torchMode = .off
                } else {
                    try device.setTorchModeOn(level: 1.0)
                }
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.isTorchOn.toggle() }
            } catch {
                print("手电筒切换失败: \(error.localizedDescription)")
            }
        }
    }

    /// 打开相册选择器
    ///
    /// 使用 PHPickerViewController（iOS 14+），无需申请相册权限
    /// 限制只能选择 1 张图片（selectionLimit = 1）
    @objc func openAlbum() {

        var config = PHPickerConfiguration()
        config.filter = .images       // 仅显示图片，过滤视频和其他类型
        config.selectionLimit = 1     // 单选模式

        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self

        present(picker, animated: true)
    }
}

// MARK: - AVCaptureMetadataOutputObjectsDelegate（实时扫码回调）

extension QRCodeScannerViewController: AVCaptureMetadataOutputObjectsDelegate {

    /// 相机识别到条码元数据时调用（在主线程，由 setMetadataObjectsDelegate 中的 queue: .main 保证）
    ///
    /// 处理流程：
    ///   1. 取第一个识别结果（通常只有一个）
    ///   2. 触发震动反馈，增强用户感知
    ///   3. 通知 delegate 扫码成功
    ///   4. 若非连续扫码模式：停止会话，根据 autoDismiss 决定是否 dismiss
    ///
    /// - Parameters:
    ///   - output: 产生元数据的输出对象
    ///   - metadataObjects: 识别到的条码元数据数组（可能包含多个）
    ///   - connection: 触发识别的采集连接
    public func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {

        // 取第一个机器可读条码对象，并提取字符串值
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let result = obj.stringValue else { return }

        // 触发系统震动反馈（通知用户扫码成功）
        AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))

        // 将结果回调给 delegate
        delegate?.qrScanner(self, didScan: result)

        // 非连续扫码模式：停止识别引擎
        if !supportContinuousScan {
            session.stopRunning()

            // 若开启自动关闭，则 dismiss 扫码控制器
            if autoDismiss {
                dismiss(animated: true)
            }
        }
    }
}

// MARK: - PHPickerViewControllerDelegate（相册图片识别）

extension QRCodeScannerViewController: PHPickerViewControllerDelegate {

    /// 用户从相册选择图片后的回调
    ///
    /// 处理流程：
    ///   1. 关闭相册选择器
    ///   2. 加载选中的 UIImage
    ///   3. 转换为 CIImage（Core Image 格式）
    ///   4. 使用 CIDetector 高精度识别二维码
    ///   5. 提取识别结果字符串，在主线程回调 delegate
    ///
    /// - Parameters:
    ///   - picker: 相册选择器控制器
    ///   - results: 用户选择的图片结果数组（限制为 1 张）
    public func picker(_ picker: PHPickerViewController,
                       didFinishPicking results: [PHPickerResult]) {

        // 先关闭相册选择器（无论是否有结果）
        picker.dismiss(animated: true)

        guard let item = results.first else { return }  // 用户未选择任何图片时直接返回

        // 异步加载图片（NSItemProvider 加载在子线程）
        item.itemProvider.loadObject(ofClass: UIImage.self) { [weak self] image, _ in

            guard let self,
                  let image = image as? UIImage,
                  let ciImage = CIImage(image: image)  // 转为 Core Image 格式，供 CIDetector 使用
            else { return }

            // 创建 QR Code 检测器，精度设为高（耗时较长但识别率高）
            let detector = CIDetector(
                ofType: CIDetectorTypeQRCode,
                context: nil,
                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
            )

            // 提取第一个 QR 码特征的消息字符串
            guard
                let feature = detector?.features(in: ciImage).first as? CIQRCodeFeature,
                let result = feature.messageString
            else { return }  // 未识别到二维码则静默忽略

            // 切回主线程更新 UI / 通知 delegate
            DispatchQueue.main.async {
                self.delegate?.qrScanner(self, didScan: result)
            }
        }
    }
}
