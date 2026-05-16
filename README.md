# TLQRCodeScanner

[![Version](https://img.shields.io/cocoapods/v/TLQRCodeScanner.svg?style=flat)](https://cocoapods.org/pods/TLQRCodeScanner)
[![License](https://img.shields.io/cocoapods/l/TLQRCodeScanner.svg?style=flat)](https://cocoapods.org/pods/TLQRCodeScanner)
[![Platform](https://img.shields.io/cocoapods/p/TLQRCodeScanner.svg?style=flat)](https://cocoapods.org/pods/TLQRCodeScanner)

基于 AVFoundation 的轻量级 iOS 二维码 / 条形码扫描库，开箱即用，支持相册识别、手电筒控制和连续扫码模式。

---

## 功能特性

- 支持 **11 种条码格式**：QR、EAN-8、EAN-13、PDF417、Code128、Code39、Code93、UPC-E、Aztec、DataMatrix、ITF-14
- **相机权限**自动检查，拒绝时引导前往系统设置
- **扫描框 UI**：四角标识 + 扫描线上下往返动画
- **手电筒**开关控制
- **相册图片识别**（PHPickerViewController，iOS 14+，无需相册权限）
- **震动反馈**（扫码成功时触发）
- **委托模式**回调：成功 / 取消 / 失败三种状态
- 支持**连续扫码**模式（批量扫码场景）
- 支持**自动关闭**控制器

---

## 要求

| 项目 | 最低版本 |
|------|---------|
| iOS | 14.0 |
| Swift | 5.0 |
| Xcode | 12.0 |

---

## 安装

### CocoaPods

在 `Podfile` 中添加：

```ruby
pod 'TLQRCodeScanner', '~> 0.1.0'
```

然后运行：

```bash
pod install
```

### Swift Package Manager

**方式一：Xcode 图形界面**

1. 打开 Xcode → 菜单 `File` → `Add Package Dependencies...`
2. 在搜索框输入仓库地址：
   ```
   https://github.com/tang335976123/QRCodeScanner.git
   ```
3. 选择版本规则（推荐 `Up to Next Major Version` → `0.1.0`）
4. 点击 `Add Package`，选择 `TLQRCodeScanner` 后确认

**方式二：Package.swift**

在 `dependencies` 中添加：

```swift
dependencies: [
    .package(
        url: "https://github.com/tang335976123/QRCodeScanner.git",
        from: "0.1.0"
    )
],
targets: [
    .target(
        name: "YourTarget",
        dependencies: ["TLQRCodeScanner"]
    )
]
```

---

## 使用方法

### 基础用法

```swift
import TLQRCodeScanner

class ViewController: UIViewController {

    func openScanner() {
        let vc = QRCodeScannerViewController()
        vc.delegate = self
        vc.autoDismiss = true           // 扫码成功后自动关闭，默认 true
        vc.supportContinuousScan = false // 连续扫码模式，默认 false
        vc.modalPresentationStyle = .fullScreen
        present(vc, animated: true)
    }
}

// MARK: - QRCodeScannerDelegate

extension ViewController: QRCodeScannerDelegate {

    // 扫码成功
    func qrScanner(_ scanner: QRCodeScannerViewController, didScan result: String) {
        print("扫码结果：\(result)")
    }

    // 用户取消
    func qrScannerDidCancel(_ scanner: QRCodeScannerViewController) {
        dismiss(animated: true)
    }

    // 扫码失败
    func qrScanner(_ scanner: QRCodeScannerViewController, didFail error: Error) {
        print("扫码失败：\(error.localizedDescription)")
    }
}
```

### 自定义扫描线样式

```swift
let vc = QRCodeScannerViewController()
vc.scanLineColor = .systemBlue       // 扫描线颜色，默认绿色
vc.scanLineHeight = 3                // 扫描线高度（pt），默认 2
vc.scanAnimationDuration = 1.5      // 往返动画时长（秒），默认 2.0
vc.enableScanAnimation = true        // 是否启用扫描动画，默认 true
```

### 连续扫码模式

```swift
let vc = QRCodeScannerViewController()
vc.supportContinuousScan = true  // 扫到结果后继续识别，适用于批量扫码
vc.autoDismiss = false           // 连续扫码时建议关闭自动 dismiss
```

---

## 可配置属性

| 属性 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `delegate` | `QRCodeScannerDelegate?` | `nil` | 扫码结果回调委托 |
| `autoDismiss` | `Bool` | `true` | 扫码成功后自动关闭控制器 |
| `supportContinuousScan` | `Bool` | `false` | 连续扫码模式 |
| `enableScanAnimation` | `Bool` | `true` | 是否启用扫描线动画 |
| `scanLineColor` | `UIColor` | `.systemGreen` | 扫描线颜色 |
| `scanLineHeight` | `CGFloat` | `2` | 扫描线高度（pt） |
| `scanAnimationDuration` | `TimeInterval` | `2.0` | 扫描线往返时长（秒） |

---

## 委托方法

```swift
public protocol QRCodeScannerDelegate: AnyObject {

    /// 扫码成功，返回识别内容
    func qrScanner(_ scanner: QRCodeScannerViewController, didScan result: String)

    /// 用户主动取消
    func qrScannerDidCancel(_ scanner: QRCodeScannerViewController)

    /// 扫码过程发生错误
    func qrScanner(_ scanner: QRCodeScannerViewController, didFail error: Error)
}
```

---

## 依赖框架

| 框架 | 用途 |
|------|------|
| `AVFoundation` | 相机采集与条码元数据解析 |
| `PhotosUI` | 相册图片选择（PHPickerViewController） |
| `AudioToolbox` | 扫码成功震动反馈 |

---

## 示例工程

克隆仓库后，进入 Example 目录执行 `pod install`，用 Xcode 打开 `.xcworkspace` 运行：

```bash
git clone https://github.com/tang335976123/QRCodeScanner.git
cd QRCodeScanner/Example
pod install
open QRCodeScanner.xcworkspace
```

---

## Author

tang335976123 · 857258218@qq.com

## License

TLQRCodeScanner is available under the MIT license. See the [LICENSE](LICENSE) file for more info.
