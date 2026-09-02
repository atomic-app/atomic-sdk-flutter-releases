package io.atomic.atomic_sdk_flutter.helpers

import io.atomic.aaccore.AACCardFilterValue
import io.atomic.aaccore.AACCardListFilter
import io.atomic.atomic_sdk_flutter.AACFlutterLogger
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException

/**
 * Converts the card filters the wire carries into the filters the card engine applies to a feed.
 *
 * The wire carries a filter as a single entry map of operator name to value, where the value is one
 * filter value map for the operators that compare against a single value, and a list of them for
 * the operators that compare against several. A filter value map names the card property being
 * compared, so `{equalTo: {byPriority: 4}}` is one complete filter.
 *
 * The engine's filter values are typed while the wire's are not, so a runtime variable's value is
 * typed here from what the host sent. A string that reads as an ISO 8601 date-time is taken as a
 * date, because the wire cannot distinguish a date variable from a string one and the comparison
 * operators accept only the date form. Dates travel as the strings the host sent, which is what the
 * engine's filter values hold, so no calendar or formatter is involved in carrying one.
 *
 * Each filter is converted on its own. The engine reports an operator and value combination it
 * cannot express by throwing, and one filter the host got wrong must not discard the ones beside
 * it.
 */
object AACFlutterCoreCardFilters {

  private val logger = AACFlutterLogger()

  /**
   * Converts the wire's [filtersJson] into the filters the engine applies. A filter the engine
   * cannot express is logged and left out, so the returned list may be shorter than the one given.
   */
  fun cardListFiltersFrom(filtersJson: List<Map<String, *>>): List<AACCardListFilter> =
    filtersJson.flatMap { filterJson ->
      filterJson.entries.mapNotNull { (operatorName, filterValueJson) ->
        cardListFilterFrom(operatorName, filterValueJson)
      }
    }

  /**
   * Converts one operator and its value, or reports null for one that cannot be carried across.
   */
  private fun cardListFilterFrom(operatorName: String, filterValueJson: Any?): AACCardListFilter? {
    if (operatorName == CARD_INSTANCE_ID_OPERATOR) {
      // The engine filters a feed by card property, and a card instance id is not one of them.
      logger.warn(
        "Filtering by card instance id is not supported on Android, so the filter was ignored."
      )
      return null
    }

    return try {
      when (operatorName) {
        "equalTo" -> AACCardListFilter.equalTo(filterValueFrom(filterValueJson))
        "notEqualTo" -> AACCardListFilter.notEqualTo(filterValueFrom(filterValueJson))
        "greaterThan" -> AACCardListFilter.greaterThan(filterValueFrom(filterValueJson))
        "greaterThanOrEqualTo" ->
          AACCardListFilter.greaterThanOrEqualTo(filterValueFrom(filterValueJson))

        "lessThan" -> AACCardListFilter.lessThan(filterValueFrom(filterValueJson))
        "lessThanOrEqualTo" -> AACCardListFilter.lessThanOrEqualTo(filterValueFrom(filterValueJson))
        "contains" -> AACCardListFilter.contains(filterValuesFrom(filterValueJson))
        "notIn" -> AACCardListFilter.notIn(filterValuesFrom(filterValueJson))
        "between" -> AACCardListFilter.between(filterValuesFrom(filterValueJson))
        else -> throw IllegalArgumentException("'$operatorName' is not a card filter operator.")
      }
    } catch (e: Exception) {
      // Every failure is treated alike, whether the engine refused the combination, the value was
      // not the shape the operator wanted, or the operator asked for a value the list did not
      // carry. This one filter is dropped and the rest of the set still applies.
      logger.warn("The '$operatorName' card filter was ignored: ${e.message}")
      null
    }
  }

  /**
   * Reads the single filter value an operator such as `equalTo` compares against.
   */
  private fun filterValueFrom(filterValueJson: Any?): AACCardFilterValue {
    val propertyJson = filterValueJson as? Map<*, *>
      ?: throw IllegalArgumentException("Its value must name one card property.")
    val (propertyName, propertyValue) = propertyJson.entries.firstOrNull()
      ?: throw IllegalArgumentException("Its value names no card property.")

    return when (propertyName) {
      "byPriority" -> AACCardFilterValue.byPriority(
        (propertyValue as? Number)?.toInt()
          ?: throw IllegalArgumentException("A card priority must be a number.")
      )

      // The engine holds a created date as the string it compares with, which is the ISO 8601 form
      // the wire already carries.
      "byCreatedDate" -> AACCardFilterValue.byCardCreated(
        propertyValue as? String
          ?: throw IllegalArgumentException("A created date must be an ISO 8601 string.")
      )

      "byCardTemplateId" -> AACCardFilterValue.byCardTemplateId(
        propertyValue as? String
          ?: throw IllegalArgumentException("A card template id must be a string.")
      )

      "byCardTemplateName" -> AACCardFilterValue.byCardTemplateName(
        propertyValue as? String
          ?: throw IllegalArgumentException("A card template name must be a string.")
      )

      "byVariableName" -> variableFilterValueFrom(propertyValue)

      else -> throw IllegalArgumentException("'$propertyName' is not a filterable card property.")
    }
  }

  /**
   * Reads the list of filter values an operator such as `contains` compares against.
   */
  private fun filterValuesFrom(filterValueJson: Any?): List<AACCardFilterValue> {
    val filterValuesJson = filterValueJson as? List<*>
      ?: throw IllegalArgumentException("Its value must be a list of card properties.")
    return filterValuesJson.map { filterValueFrom(it) }
  }

  /**
   * Reads a runtime variable's name and value, giving the value the type the engine compares it as.
   */
  private fun variableFilterValueFrom(variableJson: Any?): AACCardFilterValue {
    val variable = variableJson as? Map<*, *>
      ?: throw IllegalArgumentException("A variable filter must name one variable and its value.")
    val (rawName, value) = variable.entries.firstOrNull()
      ?: throw IllegalArgumentException("A variable filter names no variable.")
    val name = rawName as? String
      ?: throw IllegalArgumentException("A variable name must be a string.")

    return when (value) {
      is Boolean -> AACCardFilterValue.byVariableName(name, value)
      is Number -> AACCardFilterValue.byVariableName(name, value)

      // A date reaches the wire as a string, and the comparison operators accept a variable only as
      // a number or a date, so a string that reads as a date is taken as one. The string itself is
      // what the engine compares with, so nothing is reformatted on the way through.
      is String ->
        if (readsAsDateTime(value)) {
          AACCardFilterValue.VariableName.IsoDateString(name, value)
        } else {
          AACCardFilterValue.byVariableName(name, value)
        }

      is List<*> -> when {
        value.isEmpty() ->
          throw IllegalArgumentException("A variable filter's list of values is empty.")

        value.all { it is String } ->
          AACCardFilterValue.byVariableName(name, value.map { it as String })

        value.all { it is Number } ->
          AACCardFilterValue.byVariableName(name, value.map { it as Number })

        else -> throw IllegalArgumentException(
          "A variable filter's list of values must hold either strings or numbers."
        )
      }

      else -> throw IllegalArgumentException("'$name' was given a value of an unsupported type.")
    }
  }

  /**
   * Reports whether [value] reads as an ISO 8601 date-time. Both the form the Dart layer sends for
   * a date and the offset-bearing form a host may send itself are accepted, and the check holds
   * whatever locale the device is set to.
   */
  private fun readsAsDateTime(value: String): Boolean = try {
    DateTimeFormatter.ISO_DATE_TIME.parse(value)
    true
  } catch (e: DateTimeParseException) {
    false
  }

  /** The wire's by card instance id filter, which the engine has no equivalent for. */
  private const val CARD_INSTANCE_ID_OPERATOR = "byCardInstanceId"
}
