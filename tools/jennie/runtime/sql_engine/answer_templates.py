from sql_engine.answers_inventory import format_fuel_updated, format_fuel_price, format_po_cost_change, format_cost_history, format_linked_products, format_margin, format_product_profit, format_shortage, format_out_of_stock, format_products
from sql_engine.answers_people_delivery import format_customer_profile, format_weekly_attendance, format_product_delivery, format_delivery_total, format_leave, format_wages, format_employees, format_vehicles, format_drivers
from sql_engine.answers_finance import format_unpaid_suppliers, format_inactive_suppliers, format_supplier_orders, format_overdue, format_sales_purchases, format_purchases, format_cashflow, format_weekday_sales, format_monthly_sales, format_hourly_sales, format_best_sellers, format_sales_total, format_debts, format_payables, format_pending_suppliers, format_customer_debt, format_debt_total
from ai_engine.prompts import choose_persona


def try_fast_format_answer(user_question, sql_data, persona=None):
    if not sql_data:
        return None
    first = sql_data[0]
    persona_name, _ = choose_persona(user_question)
    is_eric = (persona == 'ERIC') or (persona_name == 'ERIC')
    for formatter in FORMATTERS:
        answer = formatter(user_question, sql_data, first, is_eric)
        if answer is not None:
            return answer
    return None


FORMATTERS = (
    format_fuel_updated,
    format_fuel_price,
    format_customer_profile,
    format_weekly_attendance,
    format_po_cost_change,
    format_cost_history,
    format_linked_products,
    format_margin,
    format_product_profit,
    format_product_delivery,
    format_delivery_total,
    format_unpaid_suppliers,
    format_leave,
    format_wages,
    format_inactive_suppliers,
    format_supplier_orders,
    format_employees,
    format_overdue,
    format_vehicles,
    format_drivers,
    format_shortage,
    format_out_of_stock,
    format_sales_purchases,
    format_purchases,
    format_cashflow,
    format_weekday_sales,
    format_monthly_sales,
    format_hourly_sales,
    format_best_sellers,
    format_sales_total,
    format_debts,
    format_payables,
    format_pending_suppliers,
    format_customer_debt,
    format_debt_total,
    format_products,
)
