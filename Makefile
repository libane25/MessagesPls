.PHONY: clean package
clean:
	rm -rf packages atlas-pdf/Atlas\ PDF.app atlas-pdf/AtlasPDF-v100.zip atlas-pdf/AtlasPDF-v100.dmg
package:
	bash atlas-pdf/build.sh
	mkdir -p packages
	cp atlas-pdf/AtlasPDF-v100.zip packages/AtlasPDF-v100.zip.deb
	cp atlas-pdf/AtlasPDF-v100.dmg packages/AtlasPDF-v100.dmg.deb
	ls -lh packages/

# Atlas PDF v1.0.0 Intel Catalina build

# retry build (runner capacity)
