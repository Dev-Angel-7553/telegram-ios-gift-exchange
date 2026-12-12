import UIKit

@main
final class ExchangeDemoApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UINavigationController(rootViewController: DemoCollection())
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

final class DemoCollection: UICollectionViewController, UICollectionViewDelegateFlowLayout {
    private let gifts = Array(ExchangeSamples.gifts.dropFirst(12))
    init() { super.init(collectionViewLayout: UICollectionViewFlowLayout()) }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Luna’s Gifts"
        collectionView.backgroundColor = .systemGroupedBackground
        collectionView.contentInset = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "Gift")
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        gifts.count
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let edge = floor((collectionView.bounds.width - 56) / 3)
        return CGSize(width: edge, height: edge)
    }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Gift", for: path)
        let gift = gifts[path.item]
        if let encoded = gift.picture, let bytes = Data(base64Encoded: encoded) {
            cell.backgroundView = UIImageView(image: UIImage(data: bytes))
        }
        cell.layer.cornerRadius = 14
        cell.clipsToBounds = true
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = gift.title
        cell.accessibilityTraits = .button
        return cell
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        if let editor = ExchangePreview.make(slug: gifts[path.item].id) {
            present(editor, animated: true)
        }
    }
}
