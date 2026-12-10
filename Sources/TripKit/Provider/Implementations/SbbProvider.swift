import Foundation
import os.log
import SwiftyJSON
import CoreLocation
import MapKit

/// Schweizer Bundesbahnen (CH)
public class SbbProvider: AbstractNetworkProvider {
    
    /// Thanks a lot to @marudor! https://blog.marudor.de/SBB-Apis/
    /// This implementation however does not build anymore on the blog post, so certificate loading is no longer necessary.
    static let API_BASE = "https://active.vnext.app.sbb.ch/"
    static let GRAPH_QL = "https://graphql.www.sbb.ch/"
    static let GRAPH_QL_HEADERS = ["apollographql-client-name": "sbb-webshop-home", "apollographql-client-version": "18.2.2"]
    static let USER_AGENT = "SBBmobile/12.21.2.71.master Android/14 (Google;Pixel 6)"
    
    public override var supportedLanguages: Set<String> { ["de", "en", "fr", "it"] }
    
    private var apiKey: String
    // Random UUID serves as app token / correlation id
    private let appToken: String = UUID().uuidString
    
    private var dateFormatter: ISO8601DateFormatter {
        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.timeZone = timeZone
        return dateFormatter
    }
    private var dateFormatterDate: DateFormatter {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        dateFormatter.timeZone = timeZone
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        return dateFormatter
    }
    private var dateFormatterTime: DateFormatter {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "HH:mm:ss"
        dateFormatter.timeZone = timeZone
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        return dateFormatter
    }
    private var dateFormatterTime2: DateFormatter {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "HH:mm"
        dateFormatter.timeZone = timeZone
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        return dateFormatter
    }
    
    var P_SPLIT_NAME_FIRST_COMMA: NSRegularExpression { return try! NSRegularExpression(pattern: "^(?:([^,]*), (?!$))?([^,]*)(?:, )?$") }
    
    private lazy var timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
    
    public init(apiKey: String) {
        self.apiKey = apiKey
        super.init(networkId: .SBB)
        
        styles = [
            "I": LineStyle(backgroundColor: LineStyle.parseColor("#595B61"), foregroundColor: LineStyle.white),
            "R": LineStyle(backgroundColor: LineStyle.parseColor("#595B61"), foregroundColor: LineStyle.white),
            
            "IIC1": LineStyle(backgroundColor: LineStyle.parseColor("#F93F26"), foregroundColor: LineStyle.white),
            "IIC2": LineStyle(backgroundColor: LineStyle.parseColor("#7B85C5"), foregroundColor: LineStyle.white),
            "IIC3": LineStyle(backgroundColor: LineStyle.parseColor("#009C48"), foregroundColor: LineStyle.white),
            "IIC5": LineStyle(backgroundColor: LineStyle.parseColor("#FF9027"), foregroundColor: LineStyle.white),
            "IIC6": LineStyle(backgroundColor: LineStyle.parseColor("#88C946"), foregroundColor: LineStyle.white),
            "IIC8": LineStyle(backgroundColor: LineStyle.parseColor("#00A5E2"), foregroundColor: LineStyle.white),
            "IIC21": LineStyle(backgroundColor: LineStyle.parseColor("#FFC433"), foregroundColor: LineStyle.black),
            "IIC51": LineStyle(backgroundColor: LineStyle.parseColor("#BE1E11"), foregroundColor: LineStyle.white),
            "IIC61": LineStyle(backgroundColor: LineStyle.parseColor("#FC5CAC"), foregroundColor: LineStyle.white),
            "IIC81": LineStyle(backgroundColor: LineStyle.parseColor("#6BAAC1"), foregroundColor: LineStyle.white),
            
            "RIR13": LineStyle(backgroundColor: LineStyle.parseColor("#3BBBB8"), foregroundColor: LineStyle.white),
            "RIR15": LineStyle(backgroundColor: LineStyle.parseColor("#37BF97"), foregroundColor: LineStyle.white),
            "RIR16": LineStyle(backgroundColor: LineStyle.parseColor("#A36C2B"), foregroundColor: LineStyle.white),
            "RIR17": LineStyle(backgroundColor: LineStyle.parseColor("#1951A0"), foregroundColor: LineStyle.white),
            "RIR26": LineStyle(backgroundColor: LineStyle.parseColor("#B88C8E"), foregroundColor: LineStyle.white),
            "RIR27": LineStyle(backgroundColor: LineStyle.parseColor("#5D6A25"), foregroundColor: LineStyle.white),
            "RIR35": LineStyle(backgroundColor: LineStyle.parseColor("#0A501E"), foregroundColor: LineStyle.white),
            "RIR36": LineStyle(backgroundColor: LineStyle.parseColor("#AE2A7F"), foregroundColor: LineStyle.white),
            "RIR37": LineStyle(backgroundColor: LineStyle.parseColor("#B6DC8C"), foregroundColor: LineStyle.black),
            "RIR46": LineStyle(backgroundColor: LineStyle.parseColor("#006F8D"), foregroundColor: LineStyle.white),
            "RIR65": LineStyle(backgroundColor: LineStyle.parseColor("#0084C3"), foregroundColor: LineStyle.white),
            "RIR66": LineStyle(backgroundColor: LineStyle.parseColor("#3BBBB8"), foregroundColor: LineStyle.white),
            "RIR70": LineStyle(backgroundColor: LineStyle.parseColor("#FC91C4"), foregroundColor: LineStyle.black),
            "RIR75": LineStyle(backgroundColor: LineStyle.parseColor("#64489E"), foregroundColor: LineStyle.white),
            "RIR90": LineStyle(backgroundColor: LineStyle.parseColor("#007FA7"), foregroundColor: LineStyle.white),
            
            "RRE6": LineStyle(backgroundColor: LineStyle.parseColor("#4F1A4A"), foregroundColor: LineStyle.white),
            "RRE33": LineStyle(backgroundColor: LineStyle.parseColor("#076867"), foregroundColor: LineStyle.white),
            "RRE37": LineStyle(backgroundColor: LineStyle.parseColor("#FFAA90"), foregroundColor: LineStyle.black),
            "RRE48": LineStyle(backgroundColor: LineStyle.parseColor("#B9A96F"), foregroundColor: LineStyle.white),
        ]
        
        do {
            let identity = try Bundle.module.cert(named: "sbb-certificate", ext: "crt")
            HttpClient.cacheRootCertificate(for: "active.vnext.app.sbb.ch", certificate: identity)
        } catch let error as NSError {
            os_log("SBB: failed to load client certificate, http requests might not work! %{public}@", log: .requestLogger, type: .error, error.description)
        }
    }
    
    public override func suggestLocations(constraint: String, types: [LocationType]?, maxLocations: Int, completion: @escaping (HttpRequest, SuggestLocationsResult) -> Void) -> AsyncRequest {
        let urlBuilder = UrlBuilder(path: SbbProvider.API_BASE + "api/timetable/v1/places", encoding: .utf8)
        urlBuilder.addParameter(key: "searchText", value: constraint)
        appendPlaceTypes(types, to: urlBuilder)
        urlBuilder.addParameter(key: "maxResults", value: maxLocations)
        
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setUserAgent(SbbProvider.USER_AGENT).setHeaders(getHeaders(urlBuilder))
        return makeRequest(httpRequest) {
            try self.suggestLocationsParsing(request: httpRequest, constraint: constraint, types: types, maxLocations: maxLocations, completion: completion)
        } errorHandler: { err in
            completion(httpRequest, .failure(err))
        }
    }
    
    override func suggestLocationsParsing(request: HttpRequest, constraint: String, types: [LocationType]?, maxLocations: Int, completion: @escaping (HttpRequest, SuggestLocationsResult) -> Void) throws {
        let json = try getResponse(from: request)
        
        var locations: [SuggestedLocation] = []
        for (_, locJSON) in json["places"] {
            guard let location = parseLocation(json: locJSON) else { continue }
            if let types = types, !types.contains(location.type) && !types.contains(.any) { continue }
            locations.append(SuggestedLocation(location: location, priority: 0))
        }
        
        locations = Array(locations.prefix(maxLocations))
        
        completion(request, .success(locations: locations))
    }
    
    public override func queryNearbyLocations(location: Location, types: [LocationType]?, maxDistance: Int, maxLocations: Int, completion: @escaping (HttpRequest, NearbyLocationsResult) -> Void) -> AsyncRequest {
        guard let coord = location.coord else {
            completion(HttpRequest(urlBuilder: UrlBuilder()), .invalidId)
            return AsyncRequest(task: nil)
        }
        
        let urlBuilder = UrlBuilder(path: SbbProvider.API_BASE + "api/timetable/v1/positions/\(Double(coord.lat) / 1e6)/\(Double(coord.lon) / 1e6)/places", encoding: .utf8)
        appendPlaceTypes(types, to: urlBuilder)
        urlBuilder.addParameter(key: "radiusInMeter", value: maxDistance)
        urlBuilder.addParameter(key: "maxResults", value: min(50, maxLocations))
        
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setUserAgent(SbbProvider.USER_AGENT).setHeaders(getHeaders(urlBuilder))
        return makeRequest(httpRequest) {
            try self.queryNearbyLocationsByCoordinateParsing(request: httpRequest, location: location, types: types, maxDistance: maxDistance, maxLocations: maxLocations, completion: completion)
        } errorHandler: { err in
            completion(httpRequest, .failure(err))
        }
    }
    
    override func queryNearbyLocationsByCoordinateParsing(request: HttpRequest, location: Location, types: [LocationType]?, maxDistance: Int, maxLocations: Int, completion: @escaping (HttpRequest, NearbyLocationsResult) -> Void) throws {
        try suggestLocationsParsing(request: request, constraint: location.getUniqueShortName(), types: types ?? [.station], maxLocations: maxLocations) { _, result in
            switch result {
            case .success(let locations):
                completion(request, .success(locations: locations.map { $0.location }))
            case .failure(let error):
                completion(request, .failure(error))
            }
        }
    }
    
    public override func queryDepartures(stationId: String, departures: Bool, time: Date?, maxDepartures: Int, equivs: Bool, completion: @escaping (HttpRequest, QueryDeparturesResult) -> Void) -> AsyncRequest {
        let urlBuilder = UrlBuilder(path: SbbProvider.API_BASE + "api/timetable/v1/departure-boards", encoding: .utf8)
        urlBuilder.addParameter(key: "departureStopPlaceName", value: "_") // needs just any arbitrary name
        urlBuilder.addParameter(key: "departureStopPlaceReference", value: stationId)
        urlBuilder.addParameter(key: "departureDateTimeType", value: departures ? "DEPARTURE" : "ARRIVAL")
        if let time = time {
            appendTime(time, to: urlBuilder, parameterName: "departureDateTime")
        }
        
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setUserAgent(SbbProvider.USER_AGENT).setHeaders(getHeaders(urlBuilder))
        return makeRequest(httpRequest) {
            try self.queryDeparturesParsing(request: httpRequest, stationId: stationId, departures: departures, time: time, maxDepartures: maxDepartures, equivs: equivs, completion: completion)
        } errorHandler: { err in
            completion(httpRequest, .failure(err))
        }
    }
    
    override func queryDeparturesParsing(request: HttpRequest, stationId: String, departures: Bool, time: Date?, maxDepartures: Int, equivs: Bool, completion: @escaping (HttpRequest, QueryDeparturesResult) -> Void) throws {
        let json = try getResponse(from: request)
        
        var departures: [Departure] = []
        for departureJson in json["departures"].arrayValue {
            guard let plannedTime = parseTime(from: departureJson["departureDateTime"]) else {
                throw ParseError(reason: "failed to parse departure time")
            }
            let line = parseLine(from: departureJson["transportDesignation"])
            let position = departureJson["quayDisplayName"].string
            let destination: Location?
            if let destinationName = departureJson["directionDisplayTitle"].string {
                destination = Location(anyName: destinationName)
            } else {
                destination = nil
            }
            let journeyContext: QueryJourneyDetailContext?
            if let url = departureJson["itineraryUrl"].string, let contextId = url.replacingOccurrences(of: "api/timetable/v1/itineraries/", with: "").replacingOccurrences(of: "?routeIndexFrom=0", with: "").decodeUrl(using: .utf8) {
                journeyContext = SbbJourneyContext(contextId: contextId)
            } else {
                journeyContext = nil
            }
            
            departures.append(Departure(plannedTime: plannedTime, predictedTime: nil, line: line, position: nil, plannedPosition: position, cancelled: false, destination: destination, journeyContext: journeyContext))
        }
        if departures.isEmpty {
            completion(request, .invalidStation)
        } else {
            let stationDepartures = StationDepartures(stopLocation: Location(id: stationId), departures: departures, lines: [])
            completion(request, .success(departures: [stationDepartures]))
        }
    }
    
    public override func queryJourneyDetail(context: QueryJourneyDetailContext, completion: @escaping (HttpRequest, QueryJourneyDetailResult) -> Void) -> AsyncRequest {
        guard let context = context as? SbbJourneyContext else {
            completion(HttpRequest(urlBuilder: UrlBuilder()), .invalidId)
            return AsyncRequest(task: nil)
        }
        let urlBuilder = UrlBuilder(path: SbbProvider.GRAPH_QL, encoding: .utf8)
        let payload = encodeJson(dict: [
            "operationName": "getServiceJourneyById",
            "query": QueryJourneyDetailQuery,
            "variables": [
                "id": context.contextId,
                "language": queryLanguage?.uppercased() ?? defaultLanguage.uppercased()
            ]
        ], requestUrlEncoding: .utf8)
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setHeaders(SbbProvider.GRAPH_QL_HEADERS).setPostPayload(payload)
        return makeRequest(httpRequest) {
            try self.queryJourneyDetailParsing(request: httpRequest, context: context, completion: completion)
        } errorHandler: { err in
            completion(httpRequest, .failure(err))
        }
    }
    
    override func queryJourneyDetailParsing(request: HttpRequest, context: QueryJourneyDetailContext, completion: @escaping (HttpRequest, QueryJourneyDetailResult) -> Void) throws {
        let json = try getResponse(from: request)
        
        let leg = try parsePublicLeg(legJson: json["data", "serviceJourneyById"], legId: "0", tripId: nil, occupancyClass: "second")
        let trip = Trip(id: "", from: leg.departure, to: leg.arrival, legs: [leg], duration: leg.arrivalTime.timeIntervalSince(leg.departureTime), fares: [])
        completion(request, .success(trip: trip, leg: leg))
    }
    
    public override func queryTrips(from: Location, via: Location?, to: Location, date: Date, departure: Bool, tripOptions: TripOptions, completion: @escaping (HttpRequest, QueryTripsResult) -> Void) -> AsyncRequest {
        let urlBuilder = UrlBuilder(path: SbbProvider.GRAPH_QL, encoding: .utf8)
        let payload = encodeJson(dict: getGQLQueryTripsParameters(from: from, via: via, to: to, date: date, departure: departure, tripOptions: tripOptions, pagingCursor: nil), requestUrlEncoding: .utf8)
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setHeaders(SbbProvider.GRAPH_QL_HEADERS).setPostPayload(payload)
        return makeRequest(httpRequest) {
            try self.queryTripsParsing(request: httpRequest, from: from, via: via, to: to, date: date, departure: departure, tripOptions: tripOptions, previousContext: nil, later: false, completion: completion)
        } errorHandler: { err in
            if let err = err as? HttpError, case .invalidStatusCode(_, _) = err {
                guard let json = try? self.getResponse(from: httpRequest) else {
                    completion(httpRequest, .failure(err))
                    return
                }
                print(json)
                        
                switch json["serviceErrorCode"].stringValue {
                case "JIS-1000":
                    completion(httpRequest, .noTrips)
                case "JIS-2003":
                    completion(httpRequest, .noTrips)
                case "JIS-2004":
                    completion(httpRequest, .tooClose)
                default:
                    completion(httpRequest, .failure(err))
                }
            } else {
                completion(httpRequest, .failure(err))
            }
        }
    }
    
    private func getGQLQueryTripsParameters(from: Location, via: Location?, to: Location, date: Date, departure: Bool, tripOptions: TripOptions, pagingCursor: String?) -> [String: Any] {
        return [
            "operationName": "getTrips",
            "query": QueryTripsQueryString,
            "variables": [
                "input": [
                    "places": [
                        encodeLocation(from),
                        encodeLocation(via),
                        encodeLocation(to),
                    ].compactMap({$0}),
                    "time": encodeDate(date, departure: departure),
                    "includeEconomic": true,
                    "directConnection": false,
                    "includeAccessibility": tripOptions.accessibility == .barrierFree ? "BOARDING_ALIGHTING_SELF" : tripOptions.accessibility == .limited ? "BOARDING_ALIGHTING_BY_NOTIFICATION" : "NONE",
                    "includeNoticeAttributes": tripOptions.options?.contains(.bike) ?? false ? ["BIKE_TRANSPORT"] : [],
                    "includeTransportModes": encodeProducts(tripOptions),
                    "includeUnsharp": false,
                    "occupancy": "ALL",
                    "walkSpeed": tripOptions.walkSpeed == .slow ? 200 : tripOptions.walkSpeed == .normal ? 150 : 100
                ],
                "language": queryLanguage?.uppercased() ?? defaultLanguage.uppercased(),
                "pagingCursor": pagingCursor as Any
            ]
        ]
    }
    
    private func encodeLocation(_ location: Location?) -> [String: Any]? {
        guard let location = location else { return nil }
        if let id = location.id {
            return [
                "type": "ID",
                "value": id
            ]
        } else if let coord = location.coord {
            return [
                "type": "COORDINATES",
                "value": "[\(Double(coord.lon) / 1e6),\(Double(coord.lat) / 1e6)]"
            ]
        } else {
            return [:]
        }
    }
    
    private func encodeDate(_ date: Date, departure: Bool) -> [String: Any] {
        return [
            "date": dateFormatterDate.string(from: date),
            "time": dateFormatterTime2.string(from: date),
            "type": departure ? "DEPARTURE" : "ARRIVAL"
        ]
    }
    
    private func encodeProducts(_ tripOptions: TripOptions) -> [String] {
        var productsString: [String] = []
        for product in tripOptions.products ?? Product.allCases {
            switch product {
            case .highSpeedTrain:
                productsString.append("HIGH_SPEED_TRAIN")
                productsString.append("INTERCITY")
                productsString.append("SPECIAL_TRAIN")
            case .regionalTrain:
                productsString.append("INTERREGIO")
                productsString.append("REGIO")
            case .suburbanTrain:
                productsString.append("URBAN_TRAIN")
            case .bus:
                productsString.append("BUS")
            case .ferry:
                productsString.append("SHIP")
            case .cablecar:
                productsString.append("CABLEWAY_GONDOLA_CHAIRLIFT_FUNICULAR")
            case .tram:
                productsString.append("TRAMWAY")
            default:
                break
            }
        }
        return productsString
    }
    
    private func appendTripsParameters(to urlBuilder: UrlBuilder, from: Location, via: Location?, to: Location, date: Date, departure: Bool, tripOptions: TripOptions) {
        appendLocation(from, to: urlBuilder, prefix: "departure")
        appendLocation(to, to: urlBuilder, prefix: "arrival")
        if let via = via {
            appendLocation(via, to: urlBuilder, prefix: "via", suffix: "0")
        }
        urlBuilder.addParameter(key: "searchDate", value: dateFormatterDate.string(from: date))
        urlBuilder.addParameter(key: "searchTime", value: dateFormatterTime.string(from: date))
        urlBuilder.addParameter(key: "searchDateTimeType", value: departure ? "DEPARTURE" : "ARRIVAL")
        if tripOptions.options?.contains(.bike) ?? false {
            urlBuilder.addParameter(key: "noticeAttributes", value: "BIKE_TRANSPORT")
        }
        if let products = tripOptions.products, !products.isEmpty {
            urlBuilder.addParameter(key: "transportModes", value: encodeProducts(tripOptions).joined(separator: ","))
        }
    }
    
    override func queryTripsParsing(request: HttpRequest, from: Location, via: Location?, to: Location, date: Date, departure: Bool, tripOptions: TripOptions, previousContext: QueryTripsContext?, later: Bool, completion: @escaping (HttpRequest, QueryTripsResult) -> Void) throws {
        let json = try getResponse(from: request)["data", "trips"]
        
        var trips: [Trip] = []
        let geoDispatchGroup = DispatchGroup()
        for tripJson in json["trips"].arrayValue {
            try parseTrip(from: tripJson, fromLocation: from, toLocation: to, occupancyClass: tripOptions.tariffProfile?.tariffClass == 1 ? "first" : "second", dispatchGroup: geoDispatchGroup) { trip in
                trips.append(trip)
            }
        }
        
        let previousContext = previousContext as? SbbTripsContext
        let laterContext = later ? json["paginationCursor", "next"].string : previousContext?.laterContext ?? json["paginationCursor", "next"].string
        let earlierContext = !later ? json["paginationCursor", "previous"].string : previousContext?.laterContext ?? json["paginationCursor", "previous"].string
        let context = SbbTripsContext(from: from, via: via, to: to, date: date, departure: departure, laterContext: laterContext, earlierContext: earlierContext, tripOptions: tripOptions)
        
        geoDispatchGroup.notify(queue: .global()) {
            if trips.isEmpty {
                completion(request, .noTrips)
                return
            }
            completion(request, .success(context: context, from: nil, via: nil, to: nil, trips: trips, messages: []))
        }
    }
    
    public override func queryMoreTrips(context: QueryTripsContext, later: Bool, completion: @escaping (HttpRequest, QueryTripsResult) -> Void) -> AsyncRequest {
        guard let context = context as? SbbTripsContext else {
            completion(HttpRequest(urlBuilder: UrlBuilder()), .noTrips)
            return AsyncRequest(task: nil)
        }
        let urlBuilder = UrlBuilder(path: SbbProvider.GRAPH_QL, encoding: .utf8)
        let payload = encodeJson(dict: getGQLQueryTripsParameters(from: context.from, via: context.via, to: context.to, date: context.date, departure: context.departure, tripOptions: context.tripOptions, pagingCursor: later ? context.laterContext : context.earlierContext), requestUrlEncoding: .utf8)
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setHeaders(SbbProvider.GRAPH_QL_HEADERS).setPostPayload(payload)
        return makeRequest(httpRequest) {
            try self.queryTripsParsing(request: httpRequest, from: context.from, via: context.via, to: context.to, date: context.date, departure: context.departure, tripOptions: context.tripOptions, previousContext: context, later: later, completion: completion)
        } errorHandler: { err in
            completion(httpRequest, .failure(err))
        }
    }
    
    public override func refreshTrip(context: RefreshTripContext, completion: @escaping (HttpRequest, QueryTripsResult) -> Void) -> AsyncRequest {
        guard let context = context as? SbbRefreshTripContext else {
            completion(HttpRequest(urlBuilder: UrlBuilder()), .noTrips)
            return AsyncRequest(task: nil)
        }
        let urlBuilder = UrlBuilder(path: SbbProvider.GRAPH_QL, encoding: .utf8)
        let payload = encodeJson(dict: [
            "operationName": "getTripById",
            "query": RefreshTripQuery,
            "variables": [
                "tripId": context.tripId,
                "language": queryLanguage?.uppercased() ?? defaultLanguage.uppercased()
            ]
        ], requestUrlEncoding: .utf8)
        
        // parallel geojson request
        let requestGroup = DispatchGroup()
        var success = false
        var pathRequest: HttpRequest?
        requestGroup.enter()
        
        queryPath(for: context.tripId) { request in
            pathRequest = request
            requestGroup.leave()
        }
        
        requestGroup.enter()
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setHeaders(SbbProvider.GRAPH_QL_HEADERS).setPostPayload(payload)
        let task = makeRequest(httpRequest) {
            success = true
            requestGroup.leave()
        } errorHandler: { err in
            completion(httpRequest, .failure(err))
            requestGroup.leave()
        }
        
        requestGroup.notify(queue: .global()) {
            guard success else { return }
            do {
                try self.refreshTripParsing(request: httpRequest, context: context) { (request, response) in
                    switch response {
                    case let .success(context, from, via, to, trips, messages):
                        guard let trip = trips.first, let pathRequest else {
                            completion(httpRequest, .failure(ParseError(reason: "empty trip response")))
                            return
                        }
                        do {
                            let newLegs = try self.addGeoJsonToLegs(request: pathRequest, legs: trip.legs)
                            completion(httpRequest, .success(context: context, from: from, via: via, to: to, trips: [Trip(id: trip.id, from: trip.from, to: trip.to, legs: newLegs, duration: trip.duration, fares: trip.fares, refreshContext: trip.refreshContext)], messages: messages))
                        } catch {
                            completion(httpRequest, .failure(error))
                        }
                    default:
                        completion(httpRequest, response)
                    }
                }
            } catch {
                completion(httpRequest, .failure(error))
            }
        }
        return task
    }
    
    override func refreshTripParsing(request: HttpRequest, context: RefreshTripContext, completion: @escaping (HttpRequest, QueryTripsResult) -> Void) throws {
        let json = try getResponse(from: request)
        guard let context = context as? SbbRefreshTripContext else {
            completion(request, .sessionExpired)
            return
        }
        try parseTrip(from: json["data", "tripById"], fromLocation: context.from, toLocation: context.to, occupancyClass: context.occupancyClass) { trip in
            completion(request, .success(context: nil, from: trip.from, via: nil, to: trip.to, trips: [trip], messages: []))
        }
    }
    
    public override func queryWagonSequence(context: QueryWagonSequenceContext, completion: @escaping (HttpRequest, QueryWagonSequenceResult) -> Void) -> AsyncRequest {
        guard let context = context as? SbbWagonSequenceContext else {
            completion(HttpRequest(urlBuilder: UrlBuilder()), .invalidId)
            return AsyncRequest(task: nil)
        }
        let urlBuilder = UrlBuilder(path: SbbProvider.GRAPH_QL, encoding: .utf8)
        let payload = encodeJson(dict: [
            "query": TrainFormationsQuery,
            "variables": [
                "tripId": context.tripId,
                "language": queryLanguage?.uppercased() ?? defaultLanguage.uppercased()
            ]
        ], requestUrlEncoding: .utf8)
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setHeaders(SbbProvider.GRAPH_QL_HEADERS).setPostPayload(payload)
        return makeRequest(httpRequest) {
            try self.queryWagonSequenceParsing(request: httpRequest, context: context, completion: completion)
        } errorHandler: { err in
            completion(httpRequest, .failure(err))
        }
    }
    
    override func queryWagonSequenceParsing(request: HttpRequest, context: QueryWagonSequenceContext, completion: @escaping (HttpRequest, QueryWagonSequenceResult) -> Void) throws {
        guard let context = context as? SbbWagonSequenceContext else {
            throw ParseError(reason: "illegal context type")
        }
        let json = try getResponse(from: request)
        
        // The response contains one formation per train leg of the trip; select the one departing at the leg's departure station
        let formations = json["data", "trainFormations"].arrayValue
        let formationJson: JSON
        if let match = formations.first(where: { $0["originFormation", "stationId"].string == context.stationId }) {
            formationJson = match["originFormation"]
        } else if formations.count == 1 {
            formationJson = formations[0]["originFormation"]
        } else {
            throw ParseError(reason: "failed to find train formation")
        }
        
        let wagonSize = 20.0
        var sectors: [StationTrackSector] = []
        
        var travelDirection: WagonSequence.TravelDirection? = nil
        switch formationJson["leavingDirection"].stringValue {
        case "LEFT": travelDirection = .left
        case "RIGHT": travelDirection = .right
        default: travelDirection = nil
        }
        var wagonGroups: [WagonGroup] = []
        var previousWagonHadNoPassage = false
        for wagonGroupJson in formationJson["trainGroups"].arrayValue {
            let destination = wagonGroupJson["destination"].string
            var wagons: [Wagon] = []
            var uics: [String] = []
            
            func appendWagonGroup() {
                // Use the UIC number as designation, so that the train type can be determined with `SbbProvider.TrainType.parse(from:)`.
                // Prefer a vehicle whose train type is known (e.g. a coach instead of a locomotive).
                let designation = uics.first(where: { TrainType.parse(from: $0) != nil }) ?? uics.first ?? ""
                wagonGroups.append(WagonGroup(designation: designation, wagons: wagons, destination: destination, lineLabel: nil))
                wagons = []
                uics = []
            }
            
            for sectionJson in wagonGroupJson["sections"].arrayValue {
                let sectorName = sectionJson["name"].stringValue
                for wagonJson in sectionJson["cars"].arrayValue {
                    let number = Int(wagonJson["number"].stringValue)
                    
                    let start = sectors.last?.end ?? 0
                    let trackPosition = StationTrackSector(sectorName: sectorName, start: start, end: start + wagonSize)
                    if let lastSector = sectors.last, lastSector.sectorName == sectorName {
                        sectors.removeLast()
                        sectors.append(StationTrackSector(sectorName: sectorName, start: lastSector.start, end: lastSector.end + wagonSize))
                    } else {
                        sectors.append(StationTrackSector(sectorName: sectorName, start: start, end: start + wagonSize))
                    }
                    
                    let firstClass = wagonJson["class"].string == "FIRST"
                    let secondClass = wagonJson["class"].string == "SECOND"
                    var attributes: [WagonAttributes] = []
                    for attributeStr in wagonJson["attributes"].arrayValue {
                        let types: [WagonAttributes.`Type`]
                        switch attributeStr.stringValue {
                        case "ABTEILKINDERWAGEN": types = [.cabinInfant]
                        case "NF": types = [.boardingAid]
                        case "RS": types = [.wheelchairSpace, .toiletWheelchair]
                        case "VO": types = [.bikeSpace]
                        case "WR": types = [.bistro]
                        case "FA": types = [.zoneFamily]
                        case "RZ": types = [.zoneQuiet]
                        default: types = []
                        }
                        attributes.append(contentsOf: types.map({ WagonAttributes(attribute: $0, state: .undefined) }))
                    }
                    
                    let loadFactor = parseLoadFactor(from: wagonJson["occupancy"])
                    let closed = wagonJson["closed"].boolValue
                    wagons.append(Wagon(number: number == 0 ? nil : number, orientation: nil, trackPosition: trackPosition, attributes: attributes, firstClass: firstClass, secondClass: secondClass, loadFactor: loadFactor, isOpen: !closed))
                    if let uic = wagonJson["carUic"].string {
                        uics.append(uic)
                    }
                    
                    // No passage to the next wagon marks the end of a wagon group (e.g. two coupled multiple units).
                    // The flag may be set on both wagons adjacent to the gap. If the previous wagon was already flagged,
                    // this flag refers to the gap in front of this wagon, so it belongs to the following group.
                    let noPassage = wagonJson["displayNoPassageIcon"].boolValue
                    if noPassage && !previousWagonHadNoPassage {
                        appendWagonGroup()
                    }
                    previousWagonHadNoPassage = noPassage
                }
            }
            
            if wagons.count > 0 {
                appendWagonGroup()
            }
        }
        guard !sectors.isEmpty, !wagonGroups.compactMap({$0.wagons}).isEmpty else {
            throw ParseError(reason: "failed to parse sectors or wagon groups")
        }
        
        let track = StationTrack(trackNumber: nil, start: sectors.first?.start ?? 0, end: sectors.last?.end ?? 0, sectors: sectors)
        
        completion(request, .success(wagonSequence: WagonSequence(travelDirection: travelDirection, wagonGroups: wagonGroups, track: track)))
    }
    
    private func queryPath(for tripId: String, completion: @escaping (HttpRequest) -> Void) {
        let urlBuilder = UrlBuilder(path: SbbProvider.GRAPH_QL, encoding: .utf8)
        let payload = encodeJson(dict: [
            "query": GeoJsonQuery,
            "variables": [
                "context": tripId,
                "language": queryLanguage?.uppercased() ?? defaultLanguage.uppercased()
            ]
        ], requestUrlEncoding: .utf8)
        let httpRequest = HttpRequest(urlBuilder: urlBuilder).setHeaders(SbbProvider.GRAPH_QL_HEADERS).setPostPayload(payload)
        _ = makeRequest(httpRequest) {
            completion(httpRequest)
        } errorHandler: { err in
            completion(httpRequest)
        }
    }
    
    private func addGeoJsonToLegs(request: HttpRequest, legs: [Leg]) throws -> [Leg] {
        let json = try getResponse(from: request)
        let featuresJson = JSON(parseJSON: json["data", "geoJsonByTripContext", "features"].stringValue).arrayValue
        
        var newLegs: [Leg] = []
        
        let legIds = findInArray(featuresJson, predicate: ["legStart": JSON(booleanLiteral: true)]).map({$0["properties", "legId"].stringValue})
        
        for (idx, leg) in legs.enumerated() {
            var intermediatesJson: [JSON] = []
            if let index = legIds[safe: idx] {
                intermediatesJson = findInArray(featuresJson, predicate: [
                    "legId": JSON(stringLiteral: index),
                    "type": JSON(stringLiteral: "place"),
                ])
            }
            let departureJson = intermediatesJson.count > 0 ? intermediatesJson.removeFirst() : nil
            let departure = addCoordToLocation(leg.departure, locationJson: departureJson)
            let arrivalJson = intermediatesJson.count > 0 ? intermediatesJson.removeLast() : nil
            let arrival = addCoordToLocation(leg.arrival, locationJson: arrivalJson)
            
            switch leg {
            case let leg as PublicLeg:
                let pathJson = findInArray(featuresJson, predicate: [
                    "legId": JSON(stringLiteral: "\(idx)"),
                    "type": JSON(stringLiteral: "path"),
                    "pathType": JSON(stringLiteral: "transport"),
                ]).last
                var path: [LocationPoint] = []
                for coordinatesTuple in pathJson?["geometry", "coordinates"].array ?? [] {
                    let coordinatesArray = coordinatesTuple.arrayValue
                    guard coordinatesArray.count == 2, let lat = coordinatesArray[1].double, let lon = coordinatesArray[0].double else { continue }
                    path.append(LocationPoint(lat: Int(lat * 1e6), lon: Int(lon * 1e6)))
                }
                
                newLegs.append(PublicLeg(line: leg.line, destination: leg.destination, departure: addLocationToStopEvent(leg.departureStop, location: departure)!, arrival: addLocationToStopEvent(leg.arrivalStop, location: arrival)!, intermediateStops: leg.intermediateStops, message: leg.message, path: path, journeyContext: leg.journeyContext, wagonSequenceContext: leg.wagonSequenceContext, loadFactor: leg.loadFactor))
            case let leg as IndividualLeg:
                let pathJson = findInArray(featuresJson, predicate: [
                    "legId": JSON(stringLiteral: "\(idx)"),
                    "type": JSON(stringLiteral: "path"),
                ]).last
                var path: [LocationPoint] = []
                for coordinatesTuple in pathJson?["geometry", "coordinates"].array ?? [] {
                    let coordinatesArray = coordinatesTuple.arrayValue
                    guard coordinatesArray.count == 2, let lat = coordinatesArray[1].double, let lon = coordinatesArray[0].double else { continue }
                    path.append(LocationPoint(lat: Int(lat * 1e6), lon: Int(lon * 1e6)))
                }
                
                newLegs.append(IndividualLeg(type: leg.type, departureTime: leg.departureTime, departure: departure, arrival: arrival, arrivalTime: leg.arrivalTime, distance: departureJson?["properties", "distanceInMeter"].int ?? 0, path: path))
            default:
                throw ParseError(reason: "unknown leg type")
            }
        }
        
        return newLegs
    }
    
    private func findInArray(_ jsonArray: [JSON], predicate: [String: JSON]) -> [JSON] {
        var result: [JSON] = []
        for elem in jsonArray {
            var match = true
            for (key, value) in predicate {
                if elem["properties", key] != value {
                    match = false
                    break
                }
            }
            if match {
                result.append(elem)
            }
        }
        return result
    }
    
    private func addCoordToLocation(_ location: Location, locationJson: JSON?) -> Location {
        guard let locationJson = locationJson else { return location }
        let coordinates = locationJson["geometry", "coordinates"].arrayValue
        guard coordinates.count == 2, let lat = coordinates[1].double, let lon = coordinates[0].double else { return location }
        let coord = LocationPoint(lat: Int(lat * 1e6), lon: Int(lon * 1e6))
        return Location(type: location.type, id: location.id, coord: coord, place: location.place, name: location.name, products: location.products) ?? location
    }
    
    private func addLocationToStopEvent(_ stopEvent: StopEvent?, location: Location) -> StopEvent? {
        guard let stopEvent = stopEvent else { return nil }
        return StopEvent(location: location, plannedTime: stopEvent.plannedTime, predictedTime: stopEvent.predictedTime, plannedPlatform: stopEvent.plannedPlatform, predictedPlatform: stopEvent.predictedPlatform, cancelled: stopEvent.cancelled)
    }
    
    // MARK: parsing utils
    
    private func parseLocation(json: JSON) -> Location? {
        let type: LocationType
        switch json["placeType"].stringValue {
        case "STOP_PLACE":          type = .station
        case "POINT_OF_INTEREST":   type = .poi
        case "ADDRESS":             type = .address
        case "COORDINATES":         type = .coord
        default:                    type = .any
        }
        let id = normalize(stationId: json["identifier"].string)
        let (place, name) = split(stationName: json["displayName"].string ?? json["name"].string)
        
        let coord: LocationPoint?
        if let lat = json["coordinates", "latitude"].double, let lon = json["coordinates", "longitude"].double {
            coord = LocationPoint(lat: Int(lat * 1e6), lon: Int(lon * 1e6))
        } else {
            coord = nil
        }
        return Location(type: type, id: id, coord: coord, place: place, name: name)
    }
    
    private func gql_parsePlace(json: JSON) -> Location? {
        let id = json["id"].string
        let stationName = json["name"].string
        let type = json["__typename"].string
        let coord: LocationPoint?
        if let lat = json["centroid", "latitude"].double, let lon = json["centroid", "longitude"].double {
            coord = LocationPoint(lat: Int(lat * 1e6), lon: Int(lon * 1e6))
        } else {
            coord = nil
        }
        let (place, name) = split(stationName: type == "Address" ? nil : stationName)
        return Location(type: .station, id: id, coord: coord, place: place, name: name)
    }
    
    private func gql_parseStop(location: Location, json: JSON, cancelled: Bool, delayUndefined: Bool) -> StopEvent? {
        let plannedTime = parseTime(from: json["time"])
        let delay = json["delay"].intValue
        let predictedTime = plannedTime?.addingTimeInterval(TimeInterval(delay * 60))
        let position = json["quayFormatted"].string
        let positionChanged = json["quayChanged"].boolValue
        let plannedPosition = positionChanged && position != nil ? "?" : position
        let predictedPosition = positionChanged ? position : nil
        
        let stopEvent: StopEvent?
        if let plannedTime = plannedTime {
            stopEvent = StopEvent(location: location, plannedTime: plannedTime, predictedTime: predictedTime, plannedPlatform: plannedPosition, predictedPlatform: predictedPosition, cancelled: cancelled, undefinedDelay: delayUndefined)
        } else {
            stopEvent = nil
        }
        return stopEvent
    }
    
    private func parseStation(json: JSON) -> Location? {
        let id = normalize(stationId: json["placeReference"].string)
        let (place, name) = split(stationName: json["placeName"].string)
        
        let coord: LocationPoint?
        if let lat = json["placeCoordinates", "latitude"].double, let lon = json["placeCoordinates", "longitude"].double {
            coord = LocationPoint(lat: Int(lat * 1e6), lon: Int(lon * 1e6))
        } else {
            coord = nil
        }
        return Location(type: .station, id: id, coord: coord, place: place, name: name)
    }
    
    private func parseStopPoint(stopJson: JSON) -> StopEvent? {
        let location = Location(anyName: stopJson["displayName"].string)
        let plannedTime: Date?
        let predictedTime: Date?
        if stopJson["departureTime"].exists() {
            plannedTime = parseTime(from: stopJson["departureTime", "timeAimed"])
            predictedTime = parseTime(from: stopJson["departureTime", "timeExpected"])
        } else if stopJson["arrivalTime"].exists() {
            plannedTime = parseTime(from: stopJson["arrivalTime", "timeAimed"])
            predictedTime = parseTime(from: stopJson["arrivalTime", "timeExpected"])
        } else {
            plannedTime = nil
            predictedTime = nil
        }
        
        let position = stopJson["quay", "name"].string?.replacingOccurrences(of: "Pl. ", with: "").replacingOccurrences(of: "Gl. ", with: "")
        let positionChanged = stopJson["quay", "changed"].boolValue
        let plannedPosition = positionChanged && position != nil ? "?" : position
        let predictedPosition = positionChanged ? position : nil
        
        let stopEvent: StopEvent?
        if let plannedTime = plannedTime {
            stopEvent = StopEvent(location: location, plannedTime: plannedTime, predictedTime: predictedTime, plannedPlatform: plannedPosition, predictedPlatform: predictedPosition, cancelled: false)
        } else {
            stopEvent = nil
        }
        return stopEvent
    }
    
    private func parseTime(from json: JSON) -> Date? {
        guard let string = json.string, let time = dateFormatter.date(from: string) else {
            return nil
        }
        return time
    }
    
    private func parseLoadFactor(from json: JSON) -> LoadFactor? {
        switch json.stringValue {
        case "LOW": return .low
        case "MEDIUM": return .medium
        case "HIGH": return .high
        default: return nil
        }
    }
    
    private func gql_parseLine(from json: JSON) -> Line {
        let product: Product?
        switch json["vehicleMode"].stringValue {
        case "CABLEWAY", "CHAIRLIFT", "LIFT", "COG_RAILWAY", "CABLECAR":
            product = .cablecar
        case "TAXI":
            product = .onDemand
        case "METRO":
            product = .subway
        case "TRAIN":
            switch json["vehicleSubModeShortName"].stringValue {
            case "IC", "EC", "ICE", "TGV":
                product = .highSpeedTrain
            case "IR", "RE", "TER":
                product = .regionalTrain
            case "S":
                product = .suburbanTrain
            default:
                product = .regionalTrain
            }
        case "TRAMWAY":
            product = .tram
        case "BUS":
            product = .bus
        case "BOAT":
            product = .ferry
        default:
            product = nil
        }
        
        var label = json["vehicleSubModeShortName"].stringValue
        let number = json["number"].string
        let line = json["line"].string
        if let line = line {
            label += line
        } else if let number = number {
            label += number
        }
        
        return Line(id: nil, network: nil, product: product, label: label, name: json["name"].string, vehicleNumber: number, style: lineStyle(network: nil, product: product, label: label), attr: nil, message: nil)
    }
    
    override func lineStyle(network: String?, product: Product?, label: String?) -> LineStyle {
        if product == .highSpeedTrain {
            if label?.starts(with: "TGV") ?? false {
                return LineStyle(shape: .rect, backgroundColor: LineStyle.white, backgroundColor2: 0, foregroundColor: LineStyle.parseColor("#034c9c"), borderColor: LineStyle.parseColor("#034c9c"))
            } else if label?.starts(with: "ICE") ?? false {
                return LineStyle(shape: .rect, backgroundColor: LineStyle.white, backgroundColor2: 0, foregroundColor: LineStyle.red, borderColor: LineStyle.red)
            }
        }
        return super.lineStyle(network: network, product: product, label: label)
    }
    
    private func parseLine(from json: JSON) -> Line {
        let product: Product?
        var label: String?
        switch json["vehicleType"].stringValue {
        case "CABLEWAY", "CHAIRLIFT", "LIFT", "COG_RAILWAY", "CABLECAR":
            product = .cablecar
        case "TAXI":
            product = .onDemand
        case "METRO":
            product = .subway
        case "TRAIN":
            switch json["transportInsignia", "identifier"].stringValue {
            case "IC", "EC", "ICE", "TGV":
                product = .highSpeedTrain
            case "IR", "RE", "TER":
                product = .regionalTrain
            case "S":
                product = .suburbanTrain
            default:
                product = .regionalTrain
            }
            label = json["transportInsignia", "displayName"].string
        case "TRAMWAY":
            product = .tram
        case "BUS":
            product = .bus
        case "BOAT":
            product = .ferry
        default:
            product = nil
        }
        
        let name = json["transportDisplayName"].string
        if label == nil {
            label = json["transportInsignia", "detail"].string ?? json["transportInsignia", "displayName"].string ?? name
        }
        label = label?.replacingOccurrences(of: " ", with: "")
        
        let number = json["transportExtraInfo"].string
        if let _label = label, let last = _label.last, let number = number, !last.isNumber {
            // some high speed trains do not contain the line number in the display name
            label = _label + number
        }
        
        return Line(id: nil, network: nil, product: product, label: label, name: name, vehicleNumber: number, style: lineStyle(network: nil, product: product, label: label), attr: nil, message: nil)
    }
    
    private func parseTrip(from tripJson: JSON, fromLocation: Location, toLocation: Location, occupancyClass: String, dispatchGroup: DispatchGroup? = nil, completion: @escaping (Trip) -> Void) throws {
        let id = tripJson["id"].stringValue
        
        let tripSummary = tripJson["summary"]
        guard let from = gql_parsePlace(json: tripSummary["firstStopPlace"]), let to = gql_parsePlace(json: tripSummary["lastStopPlace"]) else {
            throw ParseError(reason: "failed to parse trip from/to")
        }
        let alternateText = tripSummary["tripStatus"]["alternativeText"].string
        
        var legs: [Leg] = []
        let jsonLegs = tripJson["legs"].arrayValue
        for (legId, legJson) in jsonLegs.enumerated() {
            let legType = legJson["__typename"].stringValue
            switch legType {
            case "PTRideLeg":
                let isFirstPublicLeg = legs.filter( { $0 is PublicLeg }).count == 0
                let publicLeg = try parsePublicLeg(legJson: legJson["serviceJourney"], legId: "\(legId)", tripId: id, occupancyClass: occupancyClass, tripStatusText: isFirstPublicLeg ? alternateText : nil)
                // Workaround for when AccessLeg does not contain any coordinates
                if legs.count > 0, let previousLeg = legs[legs.count - 1] as? IndividualLeg, previousLeg.arrival.coord == nil {
                    legs.removeLast()
                    legs.append(IndividualLeg(type: previousLeg.type, departureTime: previousLeg.departureTime, departure: previousLeg.departure, arrival: publicLeg.departure, arrivalTime: previousLeg.arrivalTime, distance: previousLeg.distance, path: previousLeg.path))
                }
                legs.append(publicLeg)
            case "ChangeLeg":
                break
            case "AccessLeg", "PTConnectionLeg":
                var from = gql_parsePlace(json: legJson["start"])
                var to = gql_parsePlace(json: legJson["end"])
                
                // Workaround for when AccessLeg does not contain any coordinates
                if legType == "AccessLeg" {
                    if legId == 0 {
                        from = fromLocation
                    }
                    if legId == jsonLegs.count - 1 {
                        to = toLocation
                    }
                    if from?.coord == nil && legs.count > 0 {
                        from = legs[legs.count - 1].arrival
                    }
                }
                
                let duration = TimeInterval(legJson["duration"].intValue * 60)
                let time: Date?
                if let last = legs.last {
                    time = last.arrivalTime
                } else if let departureTime = dateFormatter.date(from: tripSummary["departure", "time"].stringValue) {
                    let delay = tripSummary["departure", "delay"].intValue
                    time = departureTime.addingTimeInterval(TimeInterval(delay * 60)).addingTimeInterval(-duration)
                } else {
                    time = nil
                }
                guard let from = from, let to = to, let time = time else {
                    throw ParseError(reason: "failed to parse individual leg")
                }
                legs.append(IndividualLeg(type: .walk, departureTime: time, departure: from, arrival: to, arrivalTime: time.addingTimeInterval(duration), distance: 0, path: []))
            default:
                throw ParseError(reason: "unknown leg type \(legType)")
            }
        }
        let refreshContext: RefreshTripContext?
        if !id.isEmpty {
            refreshContext = SbbRefreshTripContext(tripId: id, from: fromLocation, to: toLocation, occupancyClass: occupancyClass)
        } else {
            refreshContext = nil
        }
        let duration = tripSummary["duration"].intValue
        
        /*dispatchGroup?.enter()
        queryPath(for: id, legs: legs) { newLegs in
            legs = newLegs
            dispatchGroup?.leave()
            completion(Trip(id: "", from: from, to: to, legs: legs, duration: TimeInterval(duration * 60), fares: [], refreshContext: refreshContext))
        }*/
        completion(Trip(id: "", from: from, to: to, legs: legs, duration: TimeInterval(duration * 60), fares: [], refreshContext: refreshContext))
    }
    
    private func parsePublicLeg(legJson: JSON, legId: String, tripId: String?, occupancyClass: String, tripStatusText: String? = nil) throws -> PublicLeg {
        let line = gql_parseLine(from: legJson["serviceProducts", 0])
        let destination: Location?
        if let destinationName = legJson["direction"].string {
            destination = Location(anyName: destinationName)
        } else {
            destination = nil
        }
        
        var stops: [Stop] = []
        var maxOccupancy: LoadFactor? = nil
        let jsonStopPoints = legJson["stopPoints"].arrayValue
        for (index, stopJson) in jsonStopPoints.enumerated() {
            guard let location = gql_parsePlace(json: stopJson["place"]) else { continue }
            
            let status = stopJson["stopStatus"].string
            let statusMessage = Set([stopJson["stopStatusFormatted"].string, stopJson["departure", "delayText"].string, stopJson["arrival", "delayText"].string].compactMap({$0})).joined(separator: ". ")
            let forBoarding = stopJson["forBoarding"].boolValue
            let forAlighting = stopJson["forAlighting"].boolValue
            let isFirst = index == 0
            let isLast = index == jsonStopPoints.count - 1
            let delayUndefined = stopJson["delayUndefined"].boolValue
            var cancelled = status == "CANCELLED" || status == "NOT_SERVICED"
            if (status == "END_PARTIAL_CANCELLATION" || !forAlighting) && isLast {
                cancelled = true
            } else if (status == "BEGIN_PARTIAL_CANCELLATION" || !forBoarding) && isFirst {
                cancelled = true
            } else if !forBoarding && !forAlighting {
                cancelled = true
            }
            
            let departure = gql_parseStop(location: location, json: stopJson["departure"], cancelled: cancelled, delayUndefined: delayUndefined)
            let arrival = gql_parseStop(location: location, json: stopJson["arrival"], cancelled: cancelled, delayUndefined: delayUndefined)
            
            let loadFactor = parseLoadFactor(from: stopJson["occupancy", "\(occupancyClass)Class"])
            if let loadFactor = loadFactor, maxOccupancy == nil || loadFactor.rawValue < maxOccupancy!.rawValue {
                maxOccupancy = loadFactor
            }
            
            stops.append(Stop(location: location, departure: departure, arrival: arrival, message: statusMessage))
        }
        guard stops.count >= 2 else { throw ParseError(reason: "failed to parse stops") }
        guard let departure = stops.removeFirst().departure else { throw ParseError(reason: "failed to parse leg departure") }
        guard let arrival = stops.removeLast().arrival else { throw ParseError(reason: "failed to parse leg arrival") }
        
        var messages = Set<String>()
        if let tripStatusText {
            messages.insert(tripStatusText)
        }
        for situationJson in legJson["situations"].arrayValue {
            for broadcastJson in situationJson["broadcastMessages"].arrayValue {
                guard let detail = broadcastJson["detail"].string?.stripHTMLTags() else { continue }
                messages.insert(detail)
            }
        }
        if let cancelledText = legJson["serviceAlteration", "cancelledText"].string {
            messages.insert(cancelledText)
        }
        if let partiallyCancelledText = legJson["serviceAlteration", "partiallyCancelledText"].string {
            messages.insert(partiallyCancelledText)
        }
        if let reachableText = legJson["serviceAlteration", "reachableText"].string {
            messages.insert(reachableText)
        }
        if let redirectedText = legJson["serviceAlteration", "redirectedText"].string {
            messages.insert(redirectedText)
        }
        if let unplannedStopPointsText = legJson["serviceAlteration", "unplannedStopPointsText"].string {
            messages.insert(unplannedStopPointsText)
        }
        
        var attributes = Set<Line.Attr>()
        for noticeJson in legJson["notices"].arrayValue {
            let type = noticeJson["type"].stringValue
            if type == "ATTRIBUTE" {
                guard let name = noticeJson["name"].string else { continue }
                switch name {
                case "WR", "B", "MP": attributes.insert(.restaurant)
                case "VR", "VB": attributes.insert(.bicycleCarriage)
                case "WV", "FS": attributes.insert(.wifiAvailable)
                case "NF": attributes.insert(.wheelChairAccess)
                default: break
                }
            } else if type == "INFO" {
                guard var text = noticeJson["text", "template"].string else { continue }
                for arg in noticeJson["text", "arguments"].arrayValue {
                    guard let argKey = arg["type"].string, let argValue = arg["values", 0].string else { continue }
                    text = text.replacingOccurrences(of: argKey, with: argValue)
                }
                messages.insert(text)
            }
        }
        let newLine = Line(id: line.id, network: line.network, product: line.product, label: line.label, name: line.name, number: line.number, vehicleNumber: line.vehicleNumber, style: line.style, attr: attributes.isEmpty ? nil : Array(attributes), message: line.message)
        
        let journeyContext: SbbJourneyContext?
        if let serviceId = legJson["id"].string {
            journeyContext = SbbJourneyContext(contextId: serviceId)
        } else {
            journeyContext = nil
        }
        let wagonSequenceContext: SbbWagonSequenceContext?
        if let tripId = tripId, let departureId = departure.location.id, line.product == .highSpeedTrain || line.product == .regionalTrain || line.product == .suburbanTrain {
            wagonSequenceContext = SbbWagonSequenceContext(tripId: tripId, stationId: departureId)
        } else {
            wagonSequenceContext = nil
        }
        
        /*if prevChangeLeg, let last = legs.last {
            legs.append(IndividualLeg(type: .transfer, departureTime: last.arrivalTime, departure: last.arrival, arrival: departure.location, arrivalTime: departure.time, distance: 0, path: []))
            prevChangeLeg = false
        }*/
        
        return PublicLeg(line: newLine, destination: destination, departure: departure, arrival: arrival, intermediateStops: stops, message: messages.joined(separator: "\n").emptyToNil, path: [], journeyContext: journeyContext, wagonSequenceContext: wagonSequenceContext, loadFactor: maxOccupancy)
    }
    
    /**
     Splits the station name into place and station name.
     - Parameter stationName: the display name of the station.
     - Returns: the place and name of the station.
     */
    func split(stationName: String?) -> (place: String?, name: String?) {
        guard let stationName = stationName else {
            return (nil, nil)
        }
        if let m = stationName.match(pattern: P_SPLIT_NAME_FIRST_COMMA) {
            return (m[0], m[1])
        }
        return (nil, stationName)
    }
    
    private func getHeaders(_ urlBuilder: UrlBuilder) -> [String: String]? {
        guard let url = urlBuilder.build() else { return nil }
        var headers: [String: String] = [:]
        
        let timestamp = timestampFormatter.string(from: Date())
        headers["X-API-DATE"] = timestamp
        headers["X-APP-TOKEN"] = appToken
        
        let input = url.path + timestamp
        headers["X-API-AUTHORIZATION"] = input.hmacSha1(key: apiKey).base64
        
        let lang = queryLanguage ?? defaultLanguage
        headers["Accept-Language"] = lang + "_" + lang.uppercased()
        
        return headers
    }
    
    private func appendTime(_ time: Date, to urlBuilder: UrlBuilder, parameterName: String) {
        urlBuilder.addParameter(key: parameterName, value: dateFormatter.string(from: time).replacingOccurrences(of: ":", with: "%3A").replacingOccurrences(of: "+", with: "%2B"), percentCoded: true)
    }
    
    private func appendLocation(_ location: Location, to urlBuilder: UrlBuilder, prefix: String, suffix: String = "") {
        urlBuilder.addParameter(key: "\(prefix)Name\(suffix)", value: location.getUniqueLongName())
        if let id = location.id {
            urlBuilder.addParameter(key: "\(prefix)Reference", value: id)
        } else if let coord = location.coord {
            urlBuilder.addParameter(key: "\(prefix)Reference", value: "[\(Double(coord.lon) / 1e6),\(Double(coord.lat) / 1e6)]")
        }
    }
    
    private func appendPlaceTypes(_ types: [LocationType]?, to urlBuilder: UrlBuilder) {
        if let types = types {
            var placeTypes: [String] = []
            for type in types {
                switch type {
                case .station: placeTypes.append("STOP_PLACE")
                case .poi: placeTypes.append("POINT_OF_INTEREST")
                case .address: placeTypes.append("ADDRESS")
                case .coord: placeTypes.append("COORDINATES")
                default: break
                }
            }
            urlBuilder.addParameter(key: "placeTypes", value: placeTypes.joined(separator: ","))
        }
    }
    
    private let QueryTripsQueryString = """
            query getTrips($input: TripInput!, $pagingCursor: String, $language: LanguageEnum!) {
              trips(tripInput: $input, pagingCursor: $pagingCursor, language: $language) {
                trips {
                  id
                  legs {
                    duration
                    id
                    ... on AccessLeg {
                      __typename
                      duration
                      distance
                      start {
                        __typename
                        id
                        name
                      }
                      end {
                        __typename
                        id
                        name
                      }
                    }
                    ... on PTConnectionLeg {
                      __typename
                      duration
                      start {
                        id
                        name
                        __typename
                      }
                      end {
                        id
                        name
                        __typename
                      }
                      notices {
                        ...NoticesFields
                        __typename
                      }
                    }
                    ... on AlternativeModeLeg {
                      __typename
                      mode
                      duration
                    }
                    ... on PTRideLeg {
                      __typename
                      duration
                      start {
                        id
                        name
                        centroid {
                          latitude
                          longitude
                          __typename
                        }
                        __typename
                      }
                      end {
                        id
                        name
                        centroid {
                          latitude
                          longitude
                          __typename
                        }
                        __typename
                      }
                      arrival {
                        ...ArrivalDepartureFields
                        __typename
                      }
                      departure {
                        ...ArrivalDepartureFields
                        __typename
                      }
                      serviceJourney {
                        id
                        stopPoints {
                          place {
                            id
                            name
                            centroid {
                              latitude
                              longitude
                              __typename
                            }
                            __typename
                          }
                          occupancy {
                            firstClass
                            secondClass
                            __typename
                          }
                          accessibilityBoardingAlighting {
                            limitation
                            name
                            description
                            assistanceService {
                              template
                              arguments {
                                type
                                values
                                __typename
                              }
                              __typename
                            }
                            __typename
                          }
                          stopStatus
                          stopStatusFormatted
                          arrival {
                            ...ArrivalDepartureFields
                          }
                          departure {
                            ...ArrivalDepartureFields
                          }
                          forBoarding
                          forAlighting
                          delayUndefined
                          __typename
                        }
                        serviceProducts {
                          name
                          line
                          number
                          vehicleMode
                          vehicleSubModeShortName
                          corporateIdentityIcon
                          routeIndexFrom
                          routeIndexTo
                          __typename
                        }
                        direction
                        serviceAlteration {
                          cancelled
                          cancelledText
                          partiallyCancelled
                          partiallyCancelledText
                          redirected
                          redirectedText
                          reachable
                          reachableText
                          delayText
                          unplannedStopPointsText
                          quayChangedText
                          __typename
                        }
                        situations {
                          cause
                          broadcastMessages {
                            id
                            priority
                            title
                            detail
                            detailShort
                            distributionPeriod {
                              startDate
                              endDate
                              __typename
                            }
                            audiences {
                              urls {
                                name
                                url
                                __typename
                              }
                              __typename
                            }
                            __typename
                          }
                          affectedStopPointFromIdx
                          affectedStopPointToIdx
                          __typename
                        }
                        notices {
                          ...NoticesFields
                          __typename
                        }
                        quayTypeName
                        quayTypeShortName
                        __typename
                      }
                    }
                    __typename
                  }
                  situations {
                    cause
                    broadcastMessages {
                      id
                      priority
                      title
                      detail
                      __typename
                    }
                    affectedStopPointFromIdx
                    affectedStopPointToIdx
                    __typename
                  }
                  notices {
                    ...NoticesFields
                    __typename
                  }
                  valid
                  isBuyable
                  summary {
                    duration
                    arrival {
                      ...ArrivalDepartureFields
                      __typename
                    }
                    arrivalWalk
                    lastStopPlace {
                      id
                      name
                      centroid {
                        latitude
                        longitude
                        __typename
                      }
                      __typename
                    }
                    tripStatus {
                      alternative
                      alternativeText
                      cancelledText
                      delayedUnknown
                      __typename
                    }
                    departure {
                      ...ArrivalDepartureFields
                      __typename
                    }
                    departureWalk
                    firstStopPlace {
                      id
                      name
                      centroid {
                        latitude
                        longitude
                        __typename
                      }
                      __typename
                    }
                    product {
                      name
                      line
                      number
                      vehicleMode
                      vehicleSubModeShortName
                      corporateIdentityIcon
                      __typename
                    }
                    direction
                    occupancy {
                      firstClass
                      secondClass
                      __typename
                    }
                    tripStatus {
                      cancelled
                      partiallyCancelled
                      delayed
                      delayedUnknown
                      quayChanged
                      __typename
                    }
                    boardingAlightingAccessibility {
                      name
                      limitation
                      description
                      assistanceService {
                        template
                        arguments {
                          type
                          values
                          __typename
                        }
                        __typename
                      }
                      __typename
                    }
                    international
                    __typename
                  }
                  searchHint
                  __typename
                }
                paginationCursor {
                  previous
                  next
                  __typename
                }
                __typename
              }
            }

            fragment NoticesFields on Notice {
              name
              text {
                template
                arguments {
                  type
                  values
                  __typename
                }
                __typename
              }
              type
              priority
              __typename
            }

            fragment ArrivalDepartureFields on ScheduledStopPointDetail {
              time
              delay
              delayText
              quayFormatted
              quayChanged
              quayChangedText
              __typename
            }
            """
            
    private let QueryJourneyDetailQuery = """
            query getServiceJourneyById($id: NonEmptyString!, $language: LanguageEnum!) {
              serviceJourneyById(id: $id, language: $language) {
                id
                stopPoints {
                  stopStatus
                  stopStatusFormatted
                  requestStop
                  delayUndefined
                  arrival {
                    ...ArrivalDepartureFields
                    __typename
                  }
                  departure {
                    ...ArrivalDepartureFields
                    __typename
                  }
                  accessibilityBoardingAlighting {
                    limitation
                    name
                    __typename
                  }
                  occupancy {
                    firstClass
                    secondClass
                    __typename
                  }
                  place {
                    id
                    name
                    centroid {
                      latitude
                      longitude
                      __typename
                    }
                    __typename
                  }
                  forBoarding
                  forAlighting
                  __typename
                }
                serviceProducts {
                  name
                  line
                  number
                  vehicleMode
                  vehicleSubModeShortName
                  corporateIdentityIcon
                  routeIndexFrom
                  routeIndexTo
                  __typename
                }
                direction
                serviceAlteration {
                  cancelled
                  cancelledText
                  partiallyCancelled
                  partiallyCancelledText
                  redirected
                  redirectedText
                  reachable
                  reachableText
                  delayText
                  unplannedStopPointsText
                  quayChangedText
                  __typename
                }
                situations {
                  cause
                  broadcastMessages {
                    id
                    priority
                    title
                    detail
                    detailShort
                    distributionPeriod {
                      startDate
                      endDate
                      __typename
                    }
                    audiences {
                      urls {
                        name
                        url
                        __typename
                      }
                      __typename
                    }
                    __typename
                  }
                  affectedStopPointFromIdx
                  affectedStopPointToIdx
                  __typename
                }
                notices {
                  ...NoticesFields
                  __typename
                }
                __typename
              }
            }

            fragment NoticesFields on Notice {
              name
              text {
                template
                arguments {
                  type
                  values
                  __typename
                }
                __typename
              }
              type
              priority
              __typename
            }

            fragment ArrivalDepartureFields on ScheduledStopPointDetail {
              time
              delay
              delayText
              quayFormatted
              quayChanged
              quayChangedText
              __typename
            }
            """
    
    private let RefreshTripQuery = """
            query getTripById($tripId: NonEmptyString!, $language: LanguageEnum!) {
              tripById(tripId: $tripId, language: $language) {
                id
                legs {
                  duration
                  id
                  ... on AccessLeg {
                    __typename
                    duration
                    distance
                    start {
                      __typename
                      id
                      name
                      centroid {
                        latitude
                        longitude
                        __typename
                      }
                    }
                    end {
                      __typename
                      id
                      name
                      centroid {
                        latitude
                        longitude
                        __typename
                      }
                    }
                  }
                  ... on PTConnectionLeg {
                    __typename
                    duration
                    start {
                      id
                      name
                      centroid {
                        latitude
                        longitude
                        __typename
                      }
                    }
                    end {
                      id
                      name
                      centroid {
                        latitude
                        longitude
                        __typename
                      }
                    }
                    notices {
                      ...NoticesFields
                    }
                  }
                  ... on AlternativeModeLeg {
                    __typename
                    mode
                    duration
                  }
                  ... on PTRideLeg {
                    __typename
                    duration
                    start {
                      id
                      name
                      centroid {
                        latitude
                        longitude
                        __typename
                      }
                    }
                    end {
                      id
                      name
                      centroid {
                        latitude
                        longitude
                        __typename
                      }
                    }
                    arrival {
                      ...ArrivalDepartureFields
                    }
                    departure {
                      ...ArrivalDepartureFields
                    }
                    serviceJourney {
                      id
                      stopPoints {
                        place {
                          __typename
                          id
                          name
                          centroid {
                            latitude
                            longitude
                            __typename
                          }
                        }
                        occupancy {
                          firstClass
                          secondClass
                        }
                        accessibilityBoardingAlighting {
                          limitation
                          name
                          description
                          assistanceService {
                            template
                            arguments {
                              type
                              values
                            }
                          }
                        }
                        stopStatus
                        stopStatusFormatted
                        arrival {
                          ...ArrivalDepartureFields
                        }
                        departure {
                          ...ArrivalDepartureFields
                        }
                        forBoarding
                        forAlighting
                      }
                      serviceProducts {
                        name
                        line
                        number
                        vehicleMode
                        vehicleSubModeShortName
                        corporateIdentityIcon
                        routeIndexFrom
                        routeIndexTo
                      }
                      direction
                      serviceAlteration {
                        cancelled
                        cancelledText
                        partiallyCancelled
                        partiallyCancelledText
                        redirected
                        redirectedText
                        reachable
                        reachableText
                        delayText
                        unplannedStopPointsText
                        quayChangedText
                      }
                      situations {
                        cause
                        broadcastMessages {
                          id
                          priority
                          title
                          detail
                          detailShort
                          distributionPeriod {
                            startDate
                            endDate
                          }
                          audiences {
                            urls {
                              name
                              url
                            }
                          }
                        }
                        affectedStopPointFromIdx
                        affectedStopPointToIdx
                      }
                      notices {
                        ...NoticesFields
                      }
                      quayTypeName
                      quayTypeShortName
                    }
                  }
                }
                situations {
                  cause
                  broadcastMessages {
                    id
                    priority
                    title
                    detail
                  }
                  affectedStopPointFromIdx
                  affectedStopPointToIdx
                }
                notices {
                  ...NoticesFields
                }
                valid
                isBuyable
                summary {
                  duration
                  arrival {
                    ...ArrivalDepartureFields
                  }
                  arrivalWalk
                  lastStopPlace {
                    id
                    name
                    centroid {
                      latitude
                      longitude
                      __typename
                    }
                  }
                  tripStatus {
                    alternative
                    alternativeText
                    cancelledText
                    delayedUnknown
                  }
                  departure {
                    ...ArrivalDepartureFields
                  }
                  departureWalk
                  firstStopPlace {
                    id
                    name
                    centroid {
                      latitude
                      longitude
                      __typename
                    }
                  }
                  product {
                    name
                    line
                    number
                    vehicleMode
                    vehicleSubModeShortName
                    corporateIdentityIcon
                  }
                  direction
                  occupancy {
                    firstClass
                    secondClass
                  }
                  tripStatus {
                    cancelled
                    partiallyCancelled
                    delayed
                    delayedUnknown
                    quayChanged
                  }
                  boardingAlightingAccessibility {
                    name
                    limitation
                    description
                    assistanceService {
                      template
                      arguments {
                        type
                        values
                      }
                    }
                  }
                  international
                }
                searchHint
              }
            }
            fragment NoticesFields on Notice {
              name
              text {
                template
                arguments {
                  type
                  values
                  __typename
                }
                __typename
              }
              type
              priority
              __typename
            }

            fragment ArrivalDepartureFields on ScheduledStopPointDetail {
              time
              delay
              delayText
              quayFormatted
              quayChanged
              quayChangedText
              __typename
            }
            """
    private let TrainFormationsQuery = """
        query TrainFormations($tripId: NonEmptyString!, $language: LanguageEnum!) {
            trainFormations(tripId: $tripId, language: $language) {
                originFormation {
                    leavingDirection
                    stationName
                    stationId
                    trainGroups {
                        sections {
                            name
                            cars {
                                type
                                number
                                carUic
                                class
                                occupancy
                                attributes
                                closed
                                displayNoPassageIcon
                            }
                        }
                        destination
                    }
                }
            }
        }
        """
    
    private let GeoJsonQuery = """
        query getGeoJsonByTripContext($context: String!, $language: LanguageEnum!) {
            geoJsonByTripContext(context: $context, language: $language) {
                features
                bbox
            }
        }    
        """
    
    
    /// Based on:
    /// - https://www.sbb.ch/de/reiseinformationen/services-im-zug/unsere-zuege.html
    /// - https://data.sbb.ch/explore/dataset/rollmaterial/information/
    public enum TrainType {
        case GIRUNO, ASTORO, FV_DOSTO, ICN, IC2000, IR_DOSTO_NEW, IR_DOSTO, EW_IV, FLIRT_EVO, FLIRT, REGIO_DOSTO, DOMINO, SEETALER, GTW_SEETAL, DPZ, DTZ, MOUETTE

        /// Determines the train type from a UIC vehicle number (12 digits, e.g. "94 85 0 511 014-8").
        ///
        /// - Returns `nil` for vehicles that cannot be mapped to exactly one train type
        ///   (e.g. Re 460 / Re 420, which haul both IC2000 and standard coaches; baggage, service and heritage vehicles).
        public static func parse(from uic: String) -> TrainType? {
            let d: [Int] = uic.unicodeScalars
                .filter { $0.value >= 48 && $0.value <= 57 }
                .map { Int($0.value) - 48 }

            guard d.count == 11 || d.count == 12 else { return nil }
            if d.count == 12 && checkDigit(Array(d[0..<11])) != d[11] { return nil }

            let typeCode = d[0] * 10 + d[1]   // 9x = traction unit, 50/51/61 = passenger coach
            let country = d[2] * 10 + d[3]
            guard country == 85 else { return nil } // 85 = Switzerland (SBB)

            switch d[0] {
            case 9:    return tractionType(typeCode: typeCode, d)
            case 5, 6: return coachType(typeCode: typeCode, d)
            default:   return nil
            }
        }

        /// Locomotives / multiple units: 9X 85 W SSS NNN-C
        /// W = car position within the multiple unit, SSS = class, NNN = vehicle number
        private static func tractionType(typeCode: Int, _ d: [Int]) -> TrainType? {
            let series = d[5] * 100 + d[6] * 10 + d[7]
            let number = d[8] * 100 + d[9] * 10 + d[10]

            switch typeCode {
            case 91: // locomotives
                // Re 450 run exclusively with double-deck push-pull trains (DPZ)
                return series == 450 ? .DPZ : nil

            case 93, 94: // multiple units (93 = high-speed, 94 = other)
                switch series {
                case 500:        return .ICN                                   // RABDe 500
                case 501 where typeCode == 93:
                                 return .GIRUNO                                // RABe 501
                case 502:        return .FV_DOSTO                              // RABDe/RABe 502 (IC200, IR200, IR100)
                case 503, 610:   return .ASTORO                                // RABe 503 / ETR 610
                case 511:        return (100...199).contains(number)
                                    ? .IR_DOSTO                                // RABe 511 101–124 (4-car, upgraded)
                                    : .REGIO_DOSTO                             // RABe 511 (6-car)
                case 512:        return .IR_DOSTO_NEW                          // RABe 512
                case 514:        return .DTZ                                   // RABe 514
                case 520:        return .GTW_SEETAL                            // RABe 520
                case 523 where (500...599).contains(number):
                                 return .MOUETTE                               // RABe 523 501–511
                case 521...524:  return .FLIRT                                 // RABe 521–524
                case 530:        return .SEETALER                              // RABe 530
                case 531...533:  return .FLIRT_EVO                             // RABe 531–533
                case 560:        return .DOMINO                                // RBDe 560
                default:         return nil
                }

            default:
                return nil
            }
        }

        /// Passenger coaches: 5X 85 KD-UU NNN-C
        /// K = class/category (1 = A, 2 = B, 3 = AB, 8 = dining/driving trailer/special, 9 = baggage/service)
        /// D = 6 for double-deck coaches, UU = design type
        private static func coachType(typeCode: Int, _ d: [Int]) -> TrainType? {
            guard typeCode == 50 || typeCode == 51 || typeCode == 61 else { return nil } // 55 = heritage, 60 = service

            let category = d[4]
            let deck = d[5]
            let subtype = d[6] * 10 + d[7]

            if typeCode == 50 && subtype == 43 { return .DOMINO }   // NPZ Domino coaches
            // IC2000 double-deck coaches, except for the single-deck Bt EW IV control cars (28-94), which are handled as standard coaches below
            if typeCode == 50 && subtype == 94 && !(category == 2 && deck == 8) { return .IC2000 }
            if deck == 6 {
                return (subtype == 33 || subtype == 73) ? .DPZ : nil  // DPZ / DPZplus incl. low-floor intermediate coaches
            }
            switch category {
            case 1, 2, 3, 8:
                return subtype == 35 ? nil : .EW_IV         // 35 = old NPZ coaches without Domino refurbishment
            default:
                return nil
            }
        }

        /// UIC check digit: weight the digits alternately by 2 and 1, add up the digit sums,
        /// check digit = difference to the next multiple of ten.
        private static func checkDigit(_ digits: [Int]) -> Int {
            var sum = 0
            for (i, digit) in digits.enumerated() {
                let v = digit * (i % 2 == 0 ? 2 : 1)
                sum += v / 10 + v % 10
            }
            return (10 - sum % 10) % 10
        }
    }
    
}

public class SbbTripsContext: QueryTripsContext {
    
    public override class var supportsSecureCoding: Bool { return true }
    
    public override var canQueryEarlier: Bool { return earlierContext != nil }
    public override var canQueryLater: Bool { return laterContext != nil }
    
    public let from: Location
    public let via: Location?
    public let to: Location
    public let date: Date
    public let departure: Bool
    public let laterContext: String?
    public let earlierContext: String?
    public let tripOptions: TripOptions
    
    init(from: Location, via: Location?, to: Location, date: Date, departure: Bool, laterContext: String?, earlierContext: String?, tripOptions: TripOptions) {
        self.from = from
        self.via = via
        self.to = to
        self.date = date
        self.departure = departure
        self.laterContext = laterContext
        self.earlierContext = earlierContext
        self.tripOptions = tripOptions
        super.init()
    }
    
    public required convenience init?(coder aDecoder: NSCoder) {
        guard
            let from = aDecoder.decodeObject(of: Location.self, forKey: PropertyKey.from),
            let to = aDecoder.decodeObject(of: Location.self, forKey: PropertyKey.to),
            let date = aDecoder.decodeObject(of: NSDate.self, forKey: PropertyKey.date) as Date?,
            let tripOptions = aDecoder.decodeObject(of: TripOptions.self, forKey: PropertyKey.tripOptions)
            else {
                return nil
        }
        let departure = aDecoder.decodeBool(forKey: PropertyKey.departure)
        let via = aDecoder.decodeObject(of: Location.self, forKey: PropertyKey.via)
        let laterContext = aDecoder.decodeObject(of: NSString.self, forKey: PropertyKey.laterContext) as String?
        let earlierContext = aDecoder.decodeObject(of: NSString.self, forKey: PropertyKey.earlierContext) as String?
        
        self.init(from: from, via: via, to: to, date: date, departure: departure, laterContext: laterContext, earlierContext: earlierContext, tripOptions: tripOptions)
    }
    
    public override func encode(with aCoder: NSCoder) {
        aCoder.encode(from, forKey: PropertyKey.from)
        aCoder.encode(via, forKey: PropertyKey.via)
        aCoder.encode(to, forKey: PropertyKey.to)
        aCoder.encode(date, forKey: PropertyKey.date)
        aCoder.encode(departure, forKey: PropertyKey.departure)
        aCoder.encode(earlierContext, forKey: PropertyKey.earlierContext)
        aCoder.encode(laterContext, forKey: PropertyKey.laterContext)
        aCoder.encode(tripOptions, forKey: PropertyKey.tripOptions)
    }
    
    struct PropertyKey {
        static let from = "from"
        static let via = "via"
        static let to = "to"
        static let date = "date"
        static let departure = "dep"
        static let laterContext = "laterContext"
        static let earlierContext = "earlierContext"
        static let tripOptions = "tripOptions"
    }
    
}

public class SbbRefreshTripContext: RefreshTripContext {
    
    public override class var supportsSecureCoding: Bool { return true }
    
    public let tripId: String
    public let from: Location
    public let to: Location
    public let occupancyClass: String
    
    public init(tripId: String, from: Location, to: Location, occupancyClass: String) {
        self.tripId = tripId
        self.from = from
        self.to = to
        self.occupancyClass = occupancyClass
        super.init()
    }
    
    required convenience init?(coder aDecoder: NSCoder) {
        guard let tripId = aDecoder.decodeObject(of: NSString.self, forKey: PropertyKey.tripId) as String? else { return nil }
        guard let occupancyClass = aDecoder.decodeObject(of: NSString.self, forKey: PropertyKey.occupancyClass) as String? else { return nil }
        guard let from = aDecoder.decodeObject(of: Location.self, forKey: PropertyKey.from) else { return nil }
        guard let to = aDecoder.decodeObject(of: Location.self, forKey: PropertyKey.from) else { return nil }
        self.init(tripId: tripId, from: from, to: to, occupancyClass: occupancyClass)
    }
    
    public override func encode(with aCoder: NSCoder) {
        aCoder.encode(tripId, forKey: PropertyKey.tripId)
        aCoder.encode(from, forKey: PropertyKey.from)
        aCoder.encode(to, forKey: PropertyKey.to)
        aCoder.encode(occupancyClass, forKey: PropertyKey.occupancyClass)
    }
    
    struct PropertyKey {
        static let tripId = "tripId"
        static let from = "from"
        static let to = "to"
        static let occupancyClass = "occupancyClass"
    }
}

public class SbbJourneyContext: QueryJourneyDetailContext {
    
    public override class var supportsSecureCoding: Bool { return true }
    
    public let contextId: String
    
    public init(contextId: String) {
        self.contextId = contextId
        super.init()
    }
    
    required convenience init?(coder aDecoder: NSCoder) {
        guard let contextId = aDecoder.decodeObject(of: NSString.self, forKey: PropertyKey.contextId) as String? else { return nil }
        self.init(contextId: contextId)
    }
    
    public override func encode(with aCoder: NSCoder) {
        aCoder.encode(contextId, forKey: PropertyKey.contextId)
    }
    
    struct PropertyKey {
        static let contextId = "contextId"
    }
}

public class SbbWagonSequenceContext: QueryWagonSequenceContext {
    
    public override class var supportsSecureCoding: Bool { return true }
    
    public let tripId: String
    public let stationId: String
    
    public init(tripId: String, stationId: String) {
        self.tripId = tripId
        self.stationId = stationId
        super.init()
    }
    
    required convenience init?(coder aDecoder: NSCoder) {
        guard let stationId = aDecoder.decodeObject(of: NSString.self, forKey: PropertyKey.stationId) as String?, let tripId = aDecoder.decodeObject(of: NSString.self, forKey: PropertyKey.tripId) as String? else {
            return nil
        }
        self.init(tripId: tripId, stationId: stationId)
    }
    
    public override func encode(with aCoder: NSCoder) {
        aCoder.encode(tripId, forKey: PropertyKey.tripId)
        aCoder.encode(stationId, forKey: PropertyKey.stationId)
    }
    
    struct PropertyKey {
        static let tripId = "tripId"
        static let stationId = "stationId"
        static let urlPath = "urlPath"
    }
}
