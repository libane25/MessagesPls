.PHONY: clean package
clean:
	rm -rf packages chatgpt-web-ios/Payload chatgpt-web-ios/ChatGPT-v102.ipa muse-web-ios/Payload muse-web-ios/Muse-v131.ipa
package:
	bash chatgpt-web-ios/build.sh
	bash muse-web-ios/build.sh
	mkdir -p packages
	cp chatgpt-web-ios/ChatGPT-v102.ipa packages/ChatGPT-v102.ipa.deb
	cp muse-web-ios/Muse-v131.ipa packages/Muse-v131.ipa.deb
	ls -lh packages/

# ChatGPT v1.0.2 + Muse v1.3.1 (menus, smoothness, gift hide)

# retry build (runner capacity cancelled queued run)
