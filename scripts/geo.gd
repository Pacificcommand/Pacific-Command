class_name Geo
## Map geography for the operations map: coastlines as polygons (lon, lat; east positive, so
## Hawaii is at 200+), small islands as dots (lon, lat, radius in nm), and the islands that
## can be fought over. Approximate shapes, drawn for the look of the thing and so that ships
## cannot sail through land. Longitudes west of the date line are given as negative and
## converted when read.

const LAND := {
	# Japan
	"Honshu": [[131.0, 34.0], [132.2, 35.4], [133.5, 35.5], [135.5, 35.6], [136.8, 37.3], [137.3, 36.8], [138.6, 37.9], [139.9, 39.9], [140.0, 40.9], [141.4, 41.4], [141.9, 40.0], [141.6, 38.4], [140.9, 37.0], [140.6, 35.9], [139.8, 35.0], [138.8, 34.7], [137.1, 34.6], [135.8, 33.5], [135.1, 33.9], [134.3, 33.7], [132.9, 34.2], [131.9, 33.9]],
	"Shikoku": [[132.6, 33.9], [133.3, 34.3], [134.6, 34.2], [134.7, 33.7], [134.2, 33.3], [133.0, 33.0], [132.5, 33.3]],
	"Kyushu": [[129.6, 33.3], [130.3, 33.9], [131.1, 33.9], [131.9, 33.4], [131.7, 32.6], [131.4, 31.4], [130.7, 31.0], [130.2, 31.6], [130.0, 32.7]],
	"Hokkaido": [[139.8, 41.9], [140.6, 43.0], [141.6, 43.6], [141.8, 45.3], [142.6, 45.0], [144.3, 44.1], [145.3, 44.3], [145.5, 43.3], [144.3, 42.9], [143.3, 42.0], [141.9, 42.5], [140.9, 41.8]],
	# Ryukyus and Formosa
	"Okinawa": [[127.65, 26.1], [127.85, 26.4], [128.1, 26.65], [128.3, 26.85], [128.2, 26.6], [127.95, 26.3], [127.75, 26.05]],
	"Formosa": [[120.1, 22.0], [120.3, 23.2], [120.8, 24.6], [121.5, 25.2], [121.9, 25.0], [121.7, 24.0], [121.0, 22.6], [120.7, 21.9]],
	# Philippines
	"Luzon": [[120.0, 15.6], [119.8, 16.4], [120.4, 17.6], [120.6, 18.5], [121.5, 18.6], [122.2, 18.3], [122.4, 17.0], [122.0, 15.8], [121.7, 14.6], [122.5, 14.2], [123.8, 13.3], [124.1, 12.6], [123.3, 12.9], [122.5, 13.9], [121.0, 13.8], [120.6, 14.3], [120.1, 14.9]],
	"Mindoro": [[120.3, 13.5], [121.1, 13.5], [121.5, 12.8], [121.2, 12.3], [120.5, 12.9]],
	"Samar": [[124.3, 12.5], [125.0, 12.6], [125.7, 12.2], [125.6, 11.0], [125.0, 11.1], [124.4, 11.7]],
	"Leyte": [[124.3, 11.4], [124.9, 11.3], [125.3, 10.3], [125.0, 9.9], [124.6, 10.3], [124.4, 10.9]],
	"Panay": [[121.9, 11.3], [122.6, 11.8], [123.1, 11.4], [122.7, 10.5], [122.0, 10.6]],
	"Negros": [[122.4, 10.4], [123.2, 10.9], [123.5, 10.0], [123.1, 9.1], [122.5, 9.5]],
	"Cebu": [[123.3, 11.0], [124.0, 11.2], [124.1, 10.0], [123.5, 9.7]],
	"Mindanao": [[122.0, 7.5], [122.3, 8.1], [123.5, 8.6], [124.3, 8.5], [125.2, 9.0], [126.2, 8.6], [126.6, 7.3], [126.3, 6.3], [125.4, 5.6], [125.2, 6.5], [124.0, 6.6], [123.4, 7.0], [122.4, 6.8]],
	"Palawan": [[117.2, 8.4], [118.3, 9.3], [119.3, 10.6], [119.7, 11.4], [119.3, 11.3], [118.6, 10.0], [117.6, 8.9]],
	# East Indies
	"Borneo": [[109.0, 1.8], [109.7, 2.9], [111.2, 2.8], [113.0, 3.9], [114.5, 4.8], [115.5, 5.5], [116.6, 7.0], [117.6, 6.9], [119.2, 5.3], [118.5, 4.3], [117.8, 1.0], [117.3, -0.8], [116.5, -2.5], [116.0, -3.9], [114.8, -3.9], [113.3, -3.3], [111.5, -3.0], [110.2, -2.9], [109.5, -1.3], [109.0, 0.3]],
	"Sumatra": [[95.4, 5.6], [97.3, 5.1], [98.8, 3.6], [100.4, 2.1], [102.4, 0.9], [103.8, -0.9], [104.5, -2.5], [105.9, -5.7], [104.6, -5.9], [103.5, -4.8], [102.0, -3.4], [100.9, -2.2], [99.9, -1.0], [98.6, 1.0], [96.7, 3.2], [95.3, 4.8]],
	"Java": [[105.2, -6.2], [106.5, -6.0], [108.3, -6.3], [110.4, -6.8], [112.8, -6.9], [114.4, -7.6], [114.5, -8.4], [112.0, -8.3], [109.2, -7.8], [107.0, -7.5], [105.7, -6.9]],
	"Bali-Lombok-Sumbawa": [[114.5, -8.1], [115.7, -8.4], [116.3, -8.3], [117.2, -8.4], [118.3, -8.3], [119.1, -8.6], [118.7, -9.1], [116.8, -9.0], [115.4, -8.9], [114.5, -8.7]],
	"Flores-Timor": [[119.8, -8.3], [121.8, -8.5], [123.0, -8.4], [124.0, -9.4], [125.3, -8.8], [127.1, -8.5], [127.3, -8.9], [125.8, -9.5], [124.4, -10.3], [123.5, -10.4], [122.9, -9.6], [121.5, -9.0], [120.0, -8.9]],
	"Celebes": [[119.0, 1.3], [120.1, 1.3], [120.9, 1.2], [121.5, 1.1], [123.1, 0.8], [124.3, 1.4], [125.1, 1.6], [125.1, 1.0], [124.1, 0.4], [123.0, 0.5], [121.5, 0.2], [120.7, -1.0], [121.4, -1.9], [122.5, -3.0], [122.4, -4.4], [121.5, -5.5], [120.4, -5.6], [119.9, -4.6], [119.4, -3.5], [119.0, -2.0], [118.9, -0.5]],
	"Halmahera": [[127.5, 2.1], [128.1, 2.3], [128.6, 1.8], [128.3, 1.1], [128.0, 0.4], [127.9, -0.7], [127.6, -0.4], [127.6, 0.6], [127.4, 1.4]],
	"Ceram": [[128.0, -3.3], [129.2, -3.1], [130.8, -3.2], [130.9, -3.7], [129.6, -3.6], [128.2, -3.6]],
	# New Guinea and the Bismarcks
	"New Guinea": [[131.0, -1.4], [132.5, -0.6], [134.0, -1.0], [135.5, -2.6], [137.5, -1.5], [138.8, -2.0], [140.2, -2.4], [141.8, -2.7], [143.5, -3.5], [144.6, -4.0], [145.8, -5.1], [147.2, -6.2], [147.8, -7.1], [148.4, -8.4], [149.6, -9.7], [150.6, -10.5], [149.8, -10.6], [148.3, -10.1], [147.2, -9.4], [146.2, -8.3], [144.5, -7.9], [143.3, -8.6], [142.4, -9.3], [141.0, -9.2], [139.3, -8.3], [138.1, -7.6], [137.8, -6.0], [136.1, -4.8], [134.9, -4.3], [134.2, -3.1], [132.9, -2.9], [132.2, -2.1], [131.2, -1.6]],
	"New Britain": [[148.3, -5.5], [149.5, -5.0], [150.9, -5.0], [151.8, -4.6], [152.3, -4.2], [152.0, -5.2], [151.3, -5.9], [150.2, -6.3], [149.2, -6.1]],
	"New Ireland": [[150.8, -2.6], [151.6, -3.0], [152.3, -3.6], [152.8, -4.1], [153.1, -4.6], [152.9, -4.1], [152.2, -3.3], [151.4, -2.7]],
	"Bougainville": [[154.6, -5.4], [155.2, -5.8], [155.7, -6.4], [156.0, -6.9], [155.6, -6.6], [155.1, -6.1], [154.7, -5.7]],
	# Solomons
	"Choiseul": [[156.5, -6.6], [157.2, -7.2], [157.6, -7.5], [157.2, -7.2], [156.6, -6.9]],
	"Santa Isabel": [[158.0, -7.4], [158.8, -8.0], [159.7, -8.6], [159.5, -8.8], [158.6, -8.3], [157.9, -7.6]],
	"New Georgia": [[156.8, -7.9], [157.4, -8.1], [157.9, -8.3], [158.1, -8.6], [157.6, -8.6], [157.1, -8.3]],
	"Guadalcanal": [[159.6, -9.3], [160.2, -9.5], [160.8, -9.8], [160.5, -10.0], [159.9, -9.9], [159.6, -9.6]],
	"Malaita": [[160.6, -8.4], [161.1, -8.8], [161.5, -9.4], [161.2, -9.5], [160.8, -9.0], [160.5, -8.6]],
	"San Cristobal": [[161.4, -10.2], [162.1, -10.5], [162.4, -10.8], [161.9, -10.8], [161.4, -10.5]],
	# Pacific coast of Asia and Australia
	"Korea": [[126.0, 34.5], [125.4, 36.5], [125.0, 38.3], [126.8, 39.8], [128.5, 40.5], [129.8, 41.8], [130.6, 42.5], [129.5, 40.5], [128.2, 38.1], [129.4, 36.0], [128.6, 35.0], [127.0, 34.4]],
	"China": [[109.5, 21.5], [110.5, 21.0], [112.0, 21.8], [113.8, 22.5], [115.5, 22.8], [117.0, 23.6], [118.5, 24.6], [119.7, 26.0], [120.6, 27.5], [121.8, 29.5], [121.5, 31.2], [120.0, 32.5], [120.9, 34.3], [119.2, 35.0], [120.9, 36.5], [122.2, 37.3], [119.4, 37.2], [118.9, 38.0], [117.8, 39.0], [121.0, 40.8], [122.8, 40.0], [124.4, 39.9], [124.0, 42.0], [118.0, 44.0], [108.0, 44.0], [106.0, 30.0], [106.0, 22.0], [108.3, 21.6]],
	"Indochina-Malaya": [[109.0, 21.5], [107.0, 20.8], [106.3, 19.8], [106.7, 18.4], [107.9, 16.6], [109.1, 13.8], [109.3, 11.6], [107.0, 10.3], [105.0, 9.0], [103.9, 10.7], [101.5, 12.6], [100.8, 11.6], [100.2, 9.3], [101.6, 6.6], [102.6, 5.8], [103.4, 4.4], [103.6, 2.5], [104.3, 1.3], [103.5, 1.3], [101.3, 2.9], [100.3, 5.5], [98.5, 8.0], [98.4, 10.5], [97.6, 15.6], [96.5, 16.6], [98.0, 19.5], [100.0, 20.8], [103.0, 22.5], [106.0, 23.0]],
	"Hainan": [[108.6, 18.5], [109.3, 19.9], [110.6, 20.1], [111.0, 19.6], [110.4, 18.3], [109.5, 18.2]],
	"Australia": [[131.0, -11.3], [132.6, -11.5], [136.1, -12.2], [136.9, -12.5], [135.8, -14.9], [136.0, -15.5], [137.9, -16.4], [139.3, -17.4], [140.8, -17.2], [141.6, -14.5], [142.6, -10.7], [143.5, -14.2], [145.3, -15.0], [146.3, -18.6], [148.8, -20.4], [150.9, -22.8], [153.0, -25.3], [153.6, -28.2], [152.6, -31.8], [150.6, -35.2], [147.8, -37.9], [144.9, -38.2], [141.0, -38.2], [138.1, -35.6], [135.6, -34.9], [132.0, -32.0], [124.0, -33.0], [118.0, -35.0], [115.0, -34.0], [114.6, -29.0], [113.4, -25.0], [114.5, -22.0], [118.0, -20.5], [121.5, -19.0], [123.5, -17.5], [126.0, -14.5], [128.5, -15.0], [129.7, -13.5]],
	"Tasmania": [[144.6, -41.0], [146.5, -41.2], [148.3, -42.0], [147.5, -43.4], [145.5, -43.1], [144.7, -42.0]],
	"New Zealand N": [[172.7, -34.5], [174.3, -35.5], [175.8, -37.3], [177.8, -37.6], [178.5, -37.7], [177.0, -39.3], [176.9, -40.8], [175.2, -41.6], [174.6, -39.6], [173.8, -39.2], [174.5, -37.0], [173.2, -35.2]],
	"New Zealand S": [[172.8, -40.5], [174.3, -41.2], [174.1, -42.3], [172.7, -43.9], [171.2, -45.0], [169.0, -46.6], [166.5, -45.8], [167.9, -44.1], [170.8, -42.6], [172.1, -40.9]],
	# Hawaii
	"Hawaii": [[-155.9, 19.0], [-155.0, 19.7], [-154.8, 19.5], [-155.3, 20.1], [-156.0, 20.3], [-156.1, 19.7], [-155.9, 19.1]],
	"Maui": [[-156.7, 20.9], [-156.0, 20.9], [-155.9, 20.7], [-156.4, 20.6], [-156.7, 20.8]],
	"Oahu": [[-158.3, 21.5], [-157.9, 21.7], [-157.7, 21.3], [-158.1, 21.3]],
	"Kauai": [[-159.8, 22.1], [-159.3, 22.2], [-159.3, 21.9], [-159.7, 21.9]],
	# other large islands
	"New Caledonia": [[164.0, -20.1], [165.0, -20.8], [166.5, -22.0], [167.0, -22.3], [166.4, -22.4], [165.0, -21.3], [164.1, -20.4]],
	"Espiritu Santo": [[166.6, -14.7], [167.1, -14.8], [167.2, -15.5], [166.8, -15.7], [166.6, -15.2]],
	"Palau": [[134.1, 6.9], [134.6, 7.3], [134.7, 7.7], [134.6, 7.75], [134.5, 7.4], [134.2, 7.1]],
	"Saipan-Tinian": [[145.6, 14.9], [145.7, 15.3], [145.85, 15.3], [145.8, 14.95], [145.65, 14.85]],
	"Guam": [[144.6, 13.25], [144.75, 13.55], [144.95, 13.65], [144.9, 13.4], [144.75, 13.25]],
	"Iwo Jima": [[141.28, 24.73], [141.33, 24.8], [141.4, 24.82], [141.36, 24.76], [141.3, 24.7]],
}

## Small islands and atolls: [lon, lat, radius nm]
const DOTS := [
	[182.6, 28.2, 2.0], [193.7, 28.4, 1.0], [166.6, 19.3, 1.5],                      # Midway, Laysan, Wake
	[173.0, 1.4, 1.5], [172.9, 3.1, 1.0], [172.2, 0.2, 1.0],                          # Tarawa, Makin, Abemama
	[171.2, 7.1, 1.5], [167.7, 8.7, 1.8], [162.3, 11.4, 1.5], [168.1, 7.4, 1.0], [166.9, 9.4, 1.0],  # Majuro, Kwajalein, Eniwetok, Jaluit, Wotje
	[151.8, 7.4, 3.0], [158.2, 6.9, 1.2], [163.0, 5.3, 1.0], [139.7, 10.0, 1.5], [138.1, 9.5, 1.2],  # Truk, Ponape, Kusaie, Ulithi, Yap
	[134.2, 7.0, 1.2], [131.1, 3.0, 1.0],                                              # Peleliu, Morotai-ish
	[145.3, 14.1, 1.0], [146.0, 16.3, 1.0], [145.8, 18.8, 1.0],                        # Rota, Pagan, Agrihan
	[142.2, 27.1, 1.2], [141.3, 24.0, 1.0],                                           # Chichi Jima, Minami Iwo
	[128.3, 27.0, 1.5], [129.5, 28.3, 1.8], [130.5, 30.4, 1.8], [127.0, 26.3, 1.0],  # Okinoerabu, Amami, Yakushima, Kerama
	[156.9, -8.2, 1.0], [157.1, -8.0, 0.8], [158.5, -5.0, 1.2], [159.8, -9.1, 0.6],  # Munda, Kolombangara, Buka, Tulagi
	[160.2, -8.9, 0.6], [158.7, -7.6, 1.0], [157.0, -8.8, 1.0], [165.9, -10.8, 1.0], # Florida, Russells, Rendova, Santa Cruz Is
	[167.9, -16.3, 1.5], [168.3, -17.7, 1.5], [169.3, -19.5, 1.0],                     # New Hebrides
	[178.4, -18.1, 3.0], [179.4, -16.7, 2.0], [181.0, -17.0, 1.5],                     # Fiji
	[188.2, -13.8, 1.5], [189.3, -14.3, 1.0], [184.8, -21.1, 1.0],                     # Samoa, Tonga
	[150.1, -5.3, 0.6], [147.3, -2.0, 1.5], [146.2, -2.0, 0.8], [145.9, -5.0, 0.6],   # Manus, Emirau, Madang
	[152.9, -5.0, 0.6], [146.0, 0.9, 0.8],                                            # Rabaul approaches
	[123.8, 10.1, 0.8], [125.7, 7.5, 0.6],                                            # Bohol, Davao approaches
	[130.0, -3.0, 1.0], [129.0, -2.5, 0.8], [126.7, -3.3, 1.5], [135.0, -3.8, 0.8],  # Ambon, Buru
	[142.8, -10.6, 1.0], [166.5, -21.9, 0.8], [167.4, -22.6, 1.0],                    # Torres Strait, Loyalty
]

## Islands worth fighting for: id -> {name, lon, lat, zone, base (map base at the island, or ""),
## garrison (1-4 coastal batteries), key (taking it flips the zone), shape: [[dx, dz, r, h] ...]
## circles in metres that approximate the real island for the bombardment battle}
const ISLANDS := {
	"wake": {"name": "Wake Island", "lon": 166.6, "lat": 19.3, "zone": "wake", "base": "", "garrison": 2, "key": true,
		"shape": [[0, 0, 1500, 25], [1800, 900, 1100, 20], [1600, -1100, 1000, 20]]},
	"midway": {"name": "Midway", "lon": 182.6, "lat": 28.2, "zone": "midway", "base": "Midway", "garrison": 3, "key": true,
		"shape": [[0, 0, 1400, 20], [2200, 500, 900, 15]]},
	"tarawa": {"name": "Tarawa (Betio)", "lon": 173.0, "lat": 1.4, "zone": "gilberts", "base": "", "garrison": 4, "key": true,
		"shape": [[0, 0, 900, 15], [1500, -300, 800, 12], [2900, -900, 700, 12], [4200, -1800, 700, 12], [5300, -3000, 600, 12]]},
	"makin": {"name": "Makin", "lon": 172.9, "lat": 3.1, "zone": "gilberts", "base": "", "garrison": 1, "key": false,
		"shape": [[0, 0, 1200, 15], [1800, 1200, 900, 12]]},
	"kwajalein": {"name": "Kwajalein", "lon": 167.7, "lat": 8.7, "zone": "marshalls", "base": "Kwajalein", "garrison": 4, "key": true,
		"shape": [[0, 0, 1300, 15], [2400, 0, 1100, 12], [-2200, 600, 1000, 12], [4400, -300, 900, 12]]},
	"majuro": {"name": "Majuro", "lon": 171.2, "lat": 7.1, "zone": "marshalls", "base": "Majuro", "garrison": 1, "key": false,
		"shape": [[0, 0, 1000, 12], [1600, 300, 900, 10], [3100, 500, 800, 10]]},
	"eniwetok": {"name": "Eniwetok", "lon": 162.3, "lat": 11.4, "zone": "marshalls", "base": "Eniwetok", "garrison": 3, "key": false,
		"shape": [[0, 0, 1200, 15], [1900, -600, 900, 12], [-1700, -500, 900, 12]]},
	"truk": {"name": "Truk", "lon": 151.8, "lat": 7.4, "zone": "carolines", "base": "Truk", "garrison": 4, "key": true,
		"shape": [[0, 0, 2600, 300], [4200, 1800, 1800, 220], [-3800, 2200, 1600, 200], [1500, -4200, 1700, 240]]},
	"ulithi": {"name": "Ulithi", "lon": 139.7, "lat": 10.0, "zone": "carolines", "base": "Ulithi", "garrison": 1, "key": false,
		"shape": [[0, 0, 900, 10], [1600, 900, 700, 10], [-1500, 1000, 700, 10]]},
	"rabaul": {"name": "Rabaul", "lon": 152.2, "lat": -4.2, "zone": "bismarck", "base": "Rabaul", "garrison": 4, "key": true,
		"shape": [[0, 0, 4500, 450], [5500, 2500, 3200, 380], [-4800, 3000, 3000, 300]]},
	"manus": {"name": "Manus (Admiralties)", "lon": 147.3, "lat": -2.0, "zone": "bismarck", "base": "Manus", "garrison": 2, "key": false,
		"shape": [[0, 0, 3200, 200], [4500, 600, 2400, 150], [-3800, -400, 2200, 150]]},
	"tulagi": {"name": "Tulagi and Guadalcanal", "lon": 160.1, "lat": -9.1, "zone": "solomons", "base": "Tulagi", "garrison": 3, "key": true,
		"shape": [[0, 0, 1800, 120], [-9000, 9000, 9000, 900], [-2000, 11000, 7000, 700]]},
	"munda": {"name": "Munda (New Georgia)", "lon": 156.9, "lat": -8.2, "zone": "solomons", "base": "", "garrison": 3, "key": false,
		"shape": [[0, 0, 3800, 260], [4800, -2800, 3200, 240], [-4200, 2600, 2600, 200]]},
	"bougainville": {"name": "Bougainville (Empress Augusta Bay)", "lon": 155.0, "lat": -6.2, "zone": "solomons", "base": "", "garrison": 3, "key": false,
		"shape": [[0, 0, 5500, 600], [6500, -5000, 4500, 500], [-5500, 5500, 4500, 500]]},
	"milne": {"name": "Milne Bay", "lon": 150.4, "lat": -10.4, "zone": "new_guinea", "base": "Milne Bay", "garrison": 2, "key": true,
		"shape": [[0, 4500, 5000, 500], [7000, 3000, 4000, 400], [-7000, 5500, 4500, 450]]},
	"saipan": {"name": "Saipan", "lon": 145.7, "lat": 15.2, "zone": "marianas", "base": "Saipan", "garrison": 4, "key": true,
		"shape": [[0, 0, 3000, 320], [1200, -4500, 2600, 280], [-800, 4200, 2200, 200]]},
	"guam": {"name": "Guam", "lon": 144.8, "lat": 13.4, "zone": "marianas", "base": "", "garrison": 3, "key": false,
		"shape": [[0, 0, 3600, 300], [2500, -5200, 3000, 220], [-2200, 5000, 2800, 260]]},
	"palau": {"name": "Peleliu (Palau)", "lon": 134.5, "lat": 7.3, "zone": "palau", "base": "Palau", "garrison": 4, "key": true,
		"shape": [[0, 0, 2200, 120], [1500, 3200, 1500, 90], [-800, -3500, 1300, 80]]},
	"leyte": {"name": "Leyte", "lon": 125.0, "lat": 11.0, "zone": "philippines", "base": "Leyte", "garrison": 3, "key": true,
		"shape": [[0, 0, 7000, 700], [4000, -9000, 6000, 600], [-3000, 9000, 5500, 550]]},
	"iwo": {"name": "Iwo Jima", "lon": 141.3, "lat": 24.8, "zone": "bonins", "base": "", "garrison": 4, "key": true,
		"shape": [[0, 0, 2000, 60], [-2200, 1800, 900, 170], [1800, -1800, 1600, 50]]},
	"okinawa": {"name": "Okinawa", "lon": 127.9, "lat": 26.4, "zone": "ryukyus", "base": "", "garrison": 4, "key": true,
		"shape": [[0, 0, 6000, 400], [6000, -7000, 5000, 350], [-5000, 7000, 4500, 300]]},
	"espiritu": {"name": "Espiritu Santo", "lon": 167.2, "lat": -15.5, "zone": "coral", "base": "Espiritu Santo", "garrison": 2, "key": false,
		"shape": [[0, 0, 8000, 900], [6000, -8000, 6000, 700]]},
	"noumea": {"name": "Noumea", "lon": 166.4, "lat": -22.3, "zone": "coral", "base": "Noumea", "garrison": 3, "key": true,
		"shape": [[0, -5000, 9000, 800], [9000, -9000, 7000, 700]]},
}


static func lon_fix(lon: float) -> float:
	return lon if lon > 0.0 else lon + 360.0


## Is this map point on land (coastline polygons or island dots)?
static var _boxes := []          # [Rect2 in fixed lon/lat, polygon] per LAND entry


static func on_land(lon: float, lat: float) -> bool:
	if _boxes.is_empty():
		for nm in LAND:
			var poly: Array = LAND[nm]
			var r := Rect2(Vector2(lon_fix(poly[0][0]), poly[0][1]), Vector2.ZERO)
			for q in poly:
				r = r.expand(Vector2(lon_fix(q[0]), q[1]))
			_boxes.append([r.grow(0.01), poly])
	var pt := Vector2(lon, lat)
	for bx in _boxes:
		if bx[0].has_point(pt) and _in_poly(lon, lat, bx[1]):
			return true
	for d in DOTS:
		var dl: float = lon_fix(d[0])
		if War.dist_nm(lon, lat, dl, d[1]) < d[2]:
			return true
	return false


static func _in_poly(lon: float, lat: float, poly: Array) -> bool:
	var inside := false
	var n := poly.size()
	var j := n - 1
	for i in n:
		var xi: float = lon_fix(poly[i][0]); var yi: float = poly[i][1]
		var xj: float = lon_fix(poly[j][0]); var yj: float = poly[j][1]
		if ((yi > lat) != (yj > lat)) and (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi):
			inside = not inside
		j = i
	return inside


## Does the straight track between two points cross land? Sampled every ~15 nm.
static func track_blocked(lon1: float, lat1: float, lon2: float, lat2: float) -> bool:
	var d := War.dist_nm(lon1, lat1, lon2, lat2)
	var n := maxi(1, int(d / 15.0))
	for i in range(1, n):
		var k := float(i) / n
		if on_land(lon1 + (lon2 - lon1) * k, lat1 + (lat2 - lat1) * k):
			return true
	return false


# ---------------------------------------------------------------- sea routes
# Groups on the operations map steer for their destination and dodge land a few miles ahead,
# which cannot get round a big island or out of a bay (a convoy at Rabaul bound for Milne Bay
# sat against New Britain for 600 days in a long test). sea_route finds a way by open water on a
# quarter-degree grid (A*, cells tested lazily against LAND and kept), then cuts the corners
# wherever the straight track is clear. Returns the waypoints after the start, ending at the
# destination, or [] when there is no way.

const GRID_DEG := 0.25
const GRID_LON0 := 60.0
const GRID_LAT0 := -60.0
const GRID_W := 768                # (252 - 60) / 0.25
const GRID_H := 488                # (62 + 60) / 0.25
const ROUTE_MAX_NODES := 30000
static var _cells := PackedByteArray()      # 0 unknown, 1 sea, 2 land
static var _g_cost := PackedFloat32Array()  # A* scratch, one per cell
static var _came := PackedInt32Array()
static var _no_way := {}                    # start cell * cells + goal cell -> true: searched, no route


## The nearest open sea to a point on land (a sea cell's centre), or [] if there is none within 3 degrees.
static func sea_point(lon: float, lat: float) -> Array:
	var c := _cell_of(lon, lat)
	if _cell_sea(c.x, c.y) and not on_land(lon, lat):
		return [lon, lat]
	for r in range(1, 13):
		var best := Vector2i(-1, -1)
		var bd := 1e9
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and _cell_sea(c.x + dx, c.y + dy):
					var dd := float(dx * dx + dy * dy)
					if dd < bd:
						bd = dd; best = Vector2i(c.x + dx, c.y + dy)
		if best.x >= 0:
			var p := _cell_pos(best)
			return [p.x, p.y]
	return []


static func _cell_sea(cx: int, cy: int) -> bool:
	if cx < 0 or cy < 0 or cx >= GRID_W or cy >= GRID_H:
		return false
	if _cells.is_empty():
		_cells.resize(GRID_W * GRID_H)
	var i := cy * GRID_W + cx
	if _cells[i] == 0:
		var lon := GRID_LON0 + (cx + 0.5) * GRID_DEG
		var lat := GRID_LAT0 + (cy + 0.5) * GRID_DEG
		_cells[i] = 2 if on_land(lon, lat) else 1
	return _cells[i] == 1


static func _cell_of(lon: float, lat: float) -> Vector2i:
	return Vector2i(clampi(int((lon_fix(lon) - GRID_LON0) / GRID_DEG), 0, GRID_W - 1), clampi(int((lat - GRID_LAT0) / GRID_DEG), 0, GRID_H - 1))


static func _cell_pos(c: Vector2i) -> Vector2:
	return Vector2(GRID_LON0 + (c.x + 0.5) * GRID_DEG, GRID_LAT0 + (c.y + 0.5) * GRID_DEG)


## Nearest sea cell to a cell (harbours sit on the coast, so the port's own cell may be land).
static func _sea_near(c: Vector2i) -> Vector2i:
	if _cell_sea(c.x, c.y):
		return c
	for r in range(1, 6):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and _cell_sea(c.x + dx, c.y + dy):
					return Vector2i(c.x + dx, c.y + dy)
	return c


static var route_calls := 0
static var route_fails := 0
static var route_usec := 0
static var route_nodes := 0


static func sea_route(lon0: float, lat0: float, lon1: float, lat1: float) -> Array:
	var t0 := Time.get_ticks_usec()
	var out := _sea_route(lon0, lat0, lon1, lat1)
	route_calls += 1
	route_usec += Time.get_ticks_usec() - t0
	if out.is_empty():
		route_fails += 1
	return out


## Sea cells within r of a cell, nearest first (a coast can wall a cell or two of sea into a pocket).
static func _seas_near(c: Vector2i, r: int) -> Array:
	var out := []
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if _cell_sea(c.x + dx, c.y + dy):
				out.append([dx * dx + dy * dy, (c.y + dy) * GRID_W + c.x + dx])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out.map(func(e): return e[1])


static func _sea_route(lon0: float, lat0: float, lon1: float, lat1: float) -> Array:
	var s := _sea_near(_cell_of(lon0, lat0))
	var t := _sea_near(_cell_of(lon1, lat1))
	if s == t:
		return [[lon1, lat1]]
	# any sea cell close by the start (or the goal) will do: try the start's nearest few until one is open water
	var goals := {}
	for gi in _seas_near(t, 2):
		goals[gi] = true
	goals[t.y * GRID_W + t.x] = true
	var starts := _seas_near(_cell_of(lon0, lat0), 3).slice(0, 6)
	if starts.is_empty():
		starts = [s.y * GRID_W + s.x]
	for st in starts:
		var r := _search(lon0, lat0, lon1, lat1, Vector2i(st % GRID_W, st / GRID_W), t, goals)
		if not r.is_empty():
			return r
		if route_last_n > 400:
			break             # a real search came up empty, not a pocket: there is no way
	return []


static var route_last_n := 0


static func _search(lon0: float, lat0: float, lon1: float, lat1: float, s: Vector2i, t: Vector2i, goals: Dictionary) -> Array:
	route_last_n = 0
	var pair := (s.y * GRID_W + s.x) * GRID_W * GRID_H + t.y * GRID_W + t.x
	if _no_way.has(pair):
		return []
	if _g_cost.size() != GRID_W * GRID_H:
		_g_cost.resize(GRID_W * GRID_H)
		_came.resize(GRID_W * GRID_H)
	_g_cost.fill(1e9)
	var g_cost := _g_cost
	var came := _came
	var heap: Array = []          # binary heap of [f, cell index]
	var tlat := GRID_LAT0 + (t.y + 0.5) * GRID_DEG
	const HW := 1.4               # heuristic weight: a little greedy, much faster; the corners are cut afterwards
	var si: int = s.y * GRID_W + s.x
	var ti: int = t.y * GRID_W + t.x
	g_cost[si] = 0.0
	var hc0 := cos(deg_to_rad((GRID_LAT0 + (s.y + 0.5) * GRID_DEG + tlat) * 0.5))
	_heap_push(heap, [Vector2((s.x - t.x) * hc0, s.y - t.y).length() * GRID_DEG * HW, si])
	var dxs := [1, -1, 0, 0, 1, 1, -1, -1]
	var dys := [0, 0, 1, -1, 1, -1, 1, -1]
	var n := 0
	var found := false
	while not heap.is_empty() and n < ROUTE_MAX_NODES:
		var top: Array = _heap_pop(heap)
		var ci: int = top[1]
		if goals.has(ci):
			found = true
			ti = ci
			break
		var gc: float = g_cost[ci]
		if top[0] - gc > 1e8:
			continue
		n += 1
		var cx: int = ci % GRID_W
		var cy: int = ci / GRID_W
		var clat := GRID_LAT0 + (cy + 0.5) * GRID_DEG
		var cl := cos(deg_to_rad(clat))
		var hc := cos(deg_to_rad((clat + tlat) * 0.5))
		for k8 in 8:
			var ddx: int = dxs[k8]
			var ddy: int = dys[k8]
			var nx := cx + ddx
			var ny := cy + ddy
			var ni := ny * GRID_W + nx
			if not goals.has(ni) and not _cell_sea(nx, ny):
				continue
			# no cutting a corner of land between two diagonal cells
			if ddx != 0 and ddy != 0 and not (_cell_sea(cx + ddx, cy) or _cell_sea(cx, cy + ddy)):
				continue
			var ng: float = gc + (sqrt(cl * cl + 1.0) if ddx != 0 and ddy != 0 else (cl if ddx != 0 else 1.0)) * GRID_DEG
			if ng < g_cost[ni]:
				g_cost[ni] = ng
				came[ni] = ci
				var hx := float(nx - t.x) * hc
				var hy := float(ny - t.y)
				_heap_push(heap, [ng + sqrt(hx * hx + hy * hy) * GRID_DEG * HW, ni])
	route_nodes += n
	route_last_n = n
	if not found:
		_no_way[pair] = true
		return []
	# walk back, then keep only the points where the straight track would cross land
	var cells := []
	var k := ti
	while k != si:
		cells.push_front(k)
		k = came[k]
	var pts := [Vector2(lon_fix(lon0), lat0)]
	for ci2 in cells:
		pts.append(_cell_pos(Vector2i(ci2 % GRID_W, ci2 / GRID_W)))
	pts[pts.size() - 1] = Vector2(lon1, lat1)
	var out := []
	var i := 0
	while i < pts.size() - 1:
		var j := pts.size() - 1
		while j > i + 1 and not (_grid_clear(pts[i], pts[j]) and _fine_clear(pts[i], pts[j])):
			j -= 1
		out.append([pts[j].x, pts[j].y])
		i = j
	return out


## The real coastline along a leg, every 4 nm (land thinner than a grid cell: New Ireland, the
## Gazelle peninsula), leaving out the first and last 12 nm where ports sit on the shore.
static func _fine_clear(a: Vector2, b: Vector2) -> bool:
	var d := War.dist_nm(a.x, a.y, b.x, b.y)
	var n := int(d / 4.0)
	for k in range(1, n):
		var f := float(k) / n
		if f * d < 12.0 or (1.0 - f) * d < 12.0:
			continue
		var p := a.lerp(b, f)
		if on_land(p.x, p.y):
			return false
	return true


## Is the straight line between two points open sea on the route grid? (the end cells may be land: ports)
static func _grid_clear(a: Vector2, b: Vector2) -> bool:
	var n := maxi(1, int(maxf(absf(b.x - a.x), absf(b.y - a.y)) / (GRID_DEG * 0.5)))
	var ca := _cell_of(a.x, a.y)
	var cb := _cell_of(b.x, b.y)
	for k in range(1, n):
		var p := a.lerp(b, float(k) / n)
		var c := _cell_of(p.x, p.y)
		if c != ca and c != cb and not _cell_sea(c.x, c.y):
			return false
	return true


static func _heap_push(h: Array, item: Array) -> void:
	h.append(item)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if h[p][0] <= h[i][0]:
			break
		var tmp = h[p]; h[p] = h[i]; h[i] = tmp
		i = p


static func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if not h.is_empty():
		h[0] = last
		var i := 0
		var n := h.size()
		while true:
			var l := i * 2 + 1
			var r := l + 1
			var m := i
			if l < n and h[l][0] < h[m][0]: m = l
			if r < n and h[r][0] < h[m][0]: m = r
			if m == i:
				break
			var tmp = h[m]; h[m] = h[i]; h[i] = tmp
			i = m
	return top
