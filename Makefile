.PHONY: clean package
clean:
	rm -rf packages chatgpt-web-ios/Payload chatgpt-web-ios/ChatGPT-v102.ipa
package:
	bash chatgpt-web-ios/build.sh
	mkdir -p packages
	cp chatgpt-web-ios/ChatGPT-v102.ipa packages/ChatGPT-v102.ipa.deb
	ls -lh packages/

# ChatGPT v1.0.2 menus + smoothness
