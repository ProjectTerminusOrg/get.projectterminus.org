# get.projectterminus.org

The Terminus node's install script, one file per version, at `https://get.projectterminus.org/<version>/install.sh`.
A published version never changes. The app's "Add a machine" line checks the script's SHA-256 before it runs it:
compare that digest with this list, which does not come from any instance.

| Version | SHA-256 of install.sh |
| --- | --- |
| 0.55.0 | `88551e25e95d889ef5dbe088c3d0cdf1c8e3ad7c624005411df3d1682841ef74` |
| 0.49.3 | `58709cd2209f371541794a4add8b9fad03f442ab7bcc9185f3da1cefe996794e` |
| 0.44.1 | `8bbd916055d451e4a20d15f5a7145f5dbe43b173ac2507dfeaa66f96984ef0a8` |
| 0.42.9 | `78232493d2ebb38440b3356d9a3d1d999f966cde2f980aaa615569b5dbf5e0ab` |
| 0.42.8 | `528b17446e52175ad68c545f725ab6f6411ad4e9bf7f0277adda01a3f0d0625e` |
| 0.42.7 | `cd2244bec5eab3acfcda5b4671d5b7f630b2ec23600b0d89d2ae160b8f1e9e92` |
| 0.42.3 | `4d951a0db48114dc1412624d9063ea6f9bfeca5f90fbda7d02ecaf51c9e5a8e9` |
| 0.41.2 | `f80455d1ba98c62ed98045e17a03a355ba9aa769fe8268a30d0cb0d967481001` |
| 0.41.0 | `6ada89e5c68600f13ec5be0d57ee9db988c1ad7aaf9beac6f348d71685c7d571` |
| 0.40.1 | `c7366e6d3b21b64402ad52c5cc06de325b247410f5ab03fb604c3e1ed272e002` |
| 0.39.1 | `3d35cac36b75f63c2595ad7949a707b78ae4ae1f76e71f5a59334c6f294fdb70` |
| 0.38.0 | `7c9d2704bff088975cba6f10039fe1bba9e72fb52a1c7ee4e340bb3ead369635` |
| 0.35.4 | `7a14f3986431958dfed433c609cc00fe30c75c0670aafc0be8a4947cd852d6f9` |
| 0.35.3 | `b04c372a973e93ad98f0a4dff50486daf4c6f24bdea943d6eb8365114f85c692` |
| 0.35.1 | `ef43924a63717fa5ed78f84f0c615f9731c79f1264ef20edc4bd3aa2d2819edc` |
| 0.33.4 | `dd30c85d05c7fb6340c2bee242fe5e9dd8f1896e8ec8559aae2d87b3a2f00354` |
| 0.33.2 | `99623ffb2b0f9a69d96519cf69a9c3e6ec3b5243aefd243bca72ca905cceb4e8` |

The script is licensed under the Apache License, Version 2.0: see [LICENSE](LICENSE) and [NOTICE](NOTICE).

On Ubuntu 26.04 the script may take Apptainer's package from the node's repository: see
[NOTICE.apptainer](NOTICE.apptainer) for its licences and where its source is.
