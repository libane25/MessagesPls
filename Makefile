.PHONY: clean package
clean:
	rm -rf packages staging wardhereprefs/.theos wardherecc/.theos wardherehelper/.theos
package:
	bash build.sh
	ls -lh packages/
