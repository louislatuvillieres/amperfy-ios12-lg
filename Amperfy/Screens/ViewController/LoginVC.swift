import UIKit
import AmperfyKit

extension String {
    var isHyperTextProtocolProvided: Bool {
        return hasPrefix("https://") || hasPrefix("http://")
    }
}

class LoginVC: UIViewController {

    var appDelegate: AppDelegate!
    var backendApi: BackendApi!
    var selectedApiType: BackenApiType = .notDetected
    
    @IBOutlet weak var serverUrlTF: UITextField!
    @IBOutlet weak var usernameTF: UITextField!
    @IBOutlet weak var passwordTF: UITextField!
    @IBOutlet weak var apiSelectorButton: BasicButton!
    @IBOutlet weak var loginButton: BasicButton!
    @IBOutlet weak var titleLabel: UILabel!
    
    @IBAction func serverUrlActionPressed() {
        serverUrlTF.resignFirstResponder()
        login()
    }
    @IBAction func usernameActionPressed() {
        usernameTF.resignFirstResponder()
        login()
    }
    @IBAction func passwordActionPressed() {
        passwordTF.resignFirstResponder()
        login()
    }
    @IBAction func loginPressed() {
        serverUrlTF.resignFirstResponder()
        usernameTF.resignFirstResponder()
        passwordTF.resignFirstResponder()
        login()
    }
    @IBAction func apiSelectorPressed(_ sender: Any) {
        let alert = UIAlertController(title: "Select API", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: BackenApiType.notDetected.selectorDescription, style: .default, handler: { _ in
            self.selectedApiType = .notDetected
            self.updateApiSelectorText()
        }))
        alert.addAction(UIAlertAction(title: BackenApiType.subsonic.selectorDescription, style: .default, handler: { _ in
            self.selectedApiType = .subsonic
            self.updateApiSelectorText()
        }))
        alert.addAction(UIAlertAction(title: BackenApiType.subsonic_legacy.selectorDescription, style: .default, handler: { _ in
            self.selectedApiType = .subsonic_legacy
            self.updateApiSelectorText()
        }))
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.pruneNegativeWidthConstraintsToAvoidFalseConstraintWarnings()
        self.present(alert, animated: true, completion: nil)
    }
    
    func login() {
        guard let serverUrl = serverUrlTF.text?.trimmingCharacters(in: .whitespacesAndNewlines), !serverUrl.isEmpty else {
            showErrorMsg(message: "No server URL given!")
            return
        }
        guard serverUrl.isHyperTextProtocolProvided else {
            showErrorMsg(message: "Please provide either 'https://' or 'http://' in your server URL.")
            return
        }
        guard let username = usernameTF.text, !username.isEmpty else {
            showErrorMsg(message: "No username given!")
            return
        }
        guard let password = passwordTF.text, !password.isEmpty else {
            showErrorMsg(message: "No password given!")
            return
        }

        let credentials = LoginCredentials(serverUrl: serverUrl, username: username, password: password)
        let apiType = selectedApiType
        view.isUserInteractionEnabled = false
        loginButton.alpha = 0.5
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.appDelegate.backendProxy.login(apiType: apiType, credentials: credentials) }
            DispatchQueue.main.async {
                self.view.isUserInteractionEnabled = true
                self.loginButton.alpha = 1
                self.finishLogin(credentials: credentials, result: result)
            }
        }
    }
    
    private func finishLogin(credentials: LoginCredentials, result: Result<BackenApiType, Error>) {
        do {
            credentials.backendApi = try result.get()
            appDelegate.persistentStorage.loginCredentials = credentials
            performSegue(withIdentifier: "toSync", sender: self)
        } catch let e as AuthenticationError {
            switch e.kind {
            case .notAbleToLogin:
                showErrorMsg(message: "Not able to login, please check credentials!")
            case .invalidUrl:
                showErrorMsg(message: "Server URL is invalid!")
            case .requestStatusError:
                showErrorMsg(message: "Requesting server URL finished with status response error code '\(e.message)'!")
            case .downloadError:
                showErrorMsg(message: e.message)
            }
        } catch {
            showErrorMsg(message: "Not able to login!")
        }
    }

    func showErrorMsg(message: String) {
        let alert = UIAlertController(title: "Login failed", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        alert.pruneNegativeWidthConstraintsToAvoidFalseConstraintWarnings()
        self.present(alert, animated: true, completion: nil)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        appDelegate = (UIApplication.shared.delegate as! AppDelegate)
        backendApi = appDelegate.backendApi
        applyStyle()
        updateApiSelectorText()
    }
    
    /// Apple Music style: white background, app icon, bold title, rounded gray fields, pink pill button
    private func applyStyle() {
        view.backgroundColor = .backgroundColor
        view.tintColor = .appAccent
        view.subviews.compactMap { $0 as? UILabel }.forEach { $0.textColor = .secondaryLabelColor }
        titleLabel.textColor = .labelColor
        
        for field in [serverUrlTF, usernameTF, passwordTF] {
            guard let field = field else { continue }
            field.borderStyle = .none
            field.backgroundColor = UIColor(white: 0.94, alpha: 1)
            field.textColor = .labelColor
            field.font = UIFont.systemFont(ofSize: 15)
            field.layer.cornerRadius = 10
            field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1))
            field.leftViewMode = .always
        }
        
        loginButton.backgroundColor = .appAccent
        loginButton.layer.cornerRadius = 25
        loginButton.setAttributedTitle(NSAttributedString(string: "Log In", attributes: [
            .font: UIFont.systemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: UIColor.white
        ]), for: .normal)
        
        let iconView = UIImageView(image: UIImage(named: "LaunchLogo"))
        iconView.contentMode = .scaleAspectFill
        iconView.layer.cornerRadius = 18
        iconView.layer.masksToBounds = true
        iconView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(iconView)
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            iconView.bottomAnchor.constraint(equalTo: titleLabel.topAnchor, constant: -16),
            iconView.widthAnchor.constraint(equalToConstant: 80),
            iconView.heightAnchor.constraint(equalToConstant: 80)
        ])
    }
    
    override func viewDidAppear(_ animated: Bool) {
        if let credentials = appDelegate.persistentStorage.loginCredentials {
            serverUrlTF.text = credentials.serverUrl
            usernameTF.text = credentials.username
        }
    }
    
    func updateApiSelectorText() {
        let text = NSMutableAttributedString()
        text.append( NSMutableAttributedString(string: "\(selectedApiType.selectorDescription) ",
            attributes: [
                NSAttributedString.Key.font: UIFont.systemFont(ofSize: 17.0),
                NSAttributedString.Key.foregroundColor: UIColor.labelColor
            ]
        ) )
        text.append( NSMutableAttributedString(string: FontAwesomeIcon.SortDown.asString,
            attributes: [
                NSAttributedString.Key.font: UIFont(name: FontAwesomeIcon.fontName,size: 17)!,
                NSAttributedString.Key.foregroundColor: UIColor.labelColor
            ]
        ) )
        apiSelectorButton.setAttributedTitle(text, for: .normal)
    }

}
