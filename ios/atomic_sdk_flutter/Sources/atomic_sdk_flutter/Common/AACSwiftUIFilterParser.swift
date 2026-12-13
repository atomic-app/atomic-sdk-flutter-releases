//
//  AACSwiftUIFilterParser.swift
//  atomic_sdk_flutter
//
//  Parses card-filter JSON from the Dart layer into AtomicSwiftUISDK filter values
//  (AACCardListFilter / AACCardFilterValue), shared by the API-driven stream-container observe,
//  the native card views, and the card-count observer. It discriminates numeric from boolean
//  variable values by CFBoolean type identity, so numeric byVariableName filters work.
//

import Foundation
import AtomicSwiftUISDK

final class AACSwiftUIFilterParser {

    static func parseFilters(fromJson filterJsons: [[String: Any]]?) -> [AACCardFilter] {
        var filters = [AACCardFilter]()
        for filterJson in filterJsons ?? [] {
            for filterName in filterJson.keys {
                let rawValue = filterJson[filterName]!
                var filter: AACCardFilter?
                if filterName == "byCardInstanceId" {
                    filter = AACCardListFilter.filter(byCardInstanceId: rawValue as! String)
                } else {
                    filter = tryParseFilterFromJson(filterName, filterValueJson: rawValue)
                }
                if let filter = filter { filters.append(filter) }
            }
        }
        return filters
    }

    private static func tryParseFilterFromJson(_ filterName: String, filterValueJson: Any) -> AACCardFilter? {
        var filterValues = [AACCardFilterValue]()
        if let filterValueDict = filterValueJson as? [String: Any] {
            for rawOperator in filterValueDict.keys {
                if let filterValue = tryParseFilterValue(rawOperator, rawValue: filterValueDict[rawOperator]!) { filterValues.append(filterValue) }
            }
        } else if let filterValueArray = filterValueJson as? [[String: Any]] {
            for rawFilter in filterValueArray {
                for rawOperator in rawFilter.keys {
                    if let filterValue = tryParseFilterValue(rawOperator, rawValue: rawFilter[rawOperator]!) { filterValues.append(filterValue) }
                }
            }
        }
        if filterValues.count == 0 { return nil }
        return tryParseFilterFromName(filterName, filterValues: filterValues)
    }

    private static func tryParseFilterFromName(_ filterName: String, filterValues: [AACCardFilterValue]) -> AACCardFilter? {
        if filterName == "equalTo" { return AACCardListFilter.filter(byCardsEqualTo: filterValues.first!) }
        else if filterName == "notEqualTo" { return AACCardListFilter.filter(byCardsNotEqualTo: filterValues.first!) }
        else if filterName == "greaterThan" { return AACCardListFilter.filter(byCardsGreaterThan: filterValues.first!) }
        else if filterName == "greaterThanOrEqualTo" { return AACCardListFilter.filter(byCardsGreaterThanOrEqualTo: filterValues.first!) }
        else if filterName == "lessThan" { return AACCardListFilter.filter(byCardsLessThan: filterValues.first!) }
        else if filterName == "lessThanOrEqualTo" { return AACCardListFilter.filter(byCardsLessThanOrEqualTo: filterValues.first!) }
        else if filterName == "contains" { return AACCardListFilter.filter(byCardsIn: filterValues) }
        else if filterName == "notIn" { return AACCardListFilter.filter(byCardsNotIn: filterValues) }
        else if filterName == "between" { return AACCardListFilter.filter(byCardsBetweenStartValue: filterValues[0], endValue: filterValues[1]) }
        return nil
    }

    private static func tryParseFilterValue(_ rawOperator: String, rawValue: Any) -> AACCardFilterValue? {
        if rawOperator == "byPriority" {
            return AACCardFilterValue.byPriority(Int((rawValue as! NSNumber).int32Value))
        } else if rawOperator == "byCreatedDate" {
            let date = (rawValue as! String).aacFlutter_NSDateFromDateString()
            return date != nil ? AACCardFilterValue.byCreatedDate(date! as Date) : nil
        } else if rawOperator == "byCardTemplateId" {
            return AACCardFilterValue.byCardTemplateID(rawValue as! String)
        } else if rawOperator == "byCardTemplateName" {
            return AACCardFilterValue.byCardTemplateName(rawValue as! String)
        } else if rawOperator == "byVariableName" {
            let cVars = rawValue as! [String: Any]
            for cVarName in cVars.keys {
                if let cVarValue = cVars[cVarName] {
                    if let stringValue = cVarValue as? String {
                        let cVarDate = stringValue.aacFlutter_NSDateFromDateString()
                        return cVarDate != nil ? AACCardFilterValue.byVariableName(cVarName, date: cVarDate! as Date) : AACCardFilterValue.byVariableName(cVarName, string: stringValue)
                    } else if let numberValue = cVarValue as? NSNumber {
                        // Discriminate booleans by type identity: every NSNumber responds to
                        // boolValue, so a respondsToSelector check cannot tell them apart. Dart
                        // bools arrive over the channel as CFBoolean NSNumbers; ints/doubles do not.
                        if CFGetTypeID(numberValue) == CFBooleanGetTypeID() {
                            return AACCardFilterValue.byVariableName(cVarName, boolean: numberValue.boolValue)
                        }
                        return AACCardFilterValue.byVariableName(cVarName, number: numberValue)
                    }
                }
            }
        }
        return nil
    }
}
